//! Android VPN integration: calls into the Kotlin `VpnBridge` object over JNI.
//!
//! `VpnBridge.init()` loads the app library with `System.loadLibrary`, whose `JNI_OnLoad` must call [`init_jni`].
//! It runs on a Java thread with the app class loader, so the bridge class can be resolved and cached there.
//! Rust threads can't resolve app classes with `FindClass`, so they use the cached global reference.

use anyhow::{Result, anyhow, bail};
use jni::{
    JNIEnv, JavaVM, NativeMethod,
    objects::{GlobalRef, JClass, JObject, JString, JValue},
};
use std::{
    io,
    net::{IpAddr, Ipv4Addr},
    os::fd::{AsFd, AsRawFd, RawFd},
    path::PathBuf,
    sync::OnceLock,
};

const BRIDGE_CLASS: &str = "com/wicked_code/covert_connect/VpnBridge";
const LOCAL_FRAME_CAPACITY: i32 = 16;

struct Jni {
    vm: JavaVM,
    bridge: GlobalRef,
}

static JNI: OnceLock<Jni> = OnceLock::new();

/// Must be called from `JNI_OnLoad`. `natives` are registered on the `VpnBridge` class.
pub fn init_jni(vm: JavaVM, natives: &[NativeMethod]) -> Result<()> {
    let bridge = {
        let mut env = vm.get_env()?;
        let class = env.find_class(BRIDGE_CLASS)?;
        env.register_native_methods(&class, natives)?;
        env.new_global_ref(class)?
    };
    JNI.set(Jni { vm, bridge })
        .map_err(|_| anyhow!("JNI already initialized"))
}

/// Whether the user has allowed this app to run a VPN (`VpnService.prepare` returns null).
pub fn has_vpn_consent() -> Result<bool> {
    with_bridge(|env, class| env.call_static_method(class, "hasConsent", "()Z", &[])?.z())
}

/// Excludes the socket from the VPN (`VpnService.protect`), so egress traffic doesn't loop back into the TUN.
pub fn protect_socket<S: AsFd>(socket: &S) -> io::Result<()> {
    let fd = socket.as_fd().as_raw_fd();
    let protected = with_bridge(|env, class| {
        env.call_static_method(class, "protect", "(I)Z", &[JValue::Int(fd)])?
            .z()
    })
    .map_err(io::Error::other)?;

    if protected {
        Ok(())
    } else {
        Err(io::Error::other(format!("VpnService.protect({fd}) failed")))
    }
}

/// Establishes the VPN interface and returns its fd, the caller takes ownership.
/// `apps` are the packages allowed into the VPN, `None` = all apps.
/// Blocks while the VPN service starts, so don't call it on an async executor thread.
pub fn open_tun(address: Ipv4Addr, prefix: u8, dns: Ipv4Addr, mtu: u16, apps: Option<&[String]>) -> Result<RawFd> {
    let fd = with_bridge(|env, class| {
        let address = env.new_string(address.to_string())?;
        let dns = env.new_string(dns.to_string())?;
        let apps = match apps {
            Some(apps) => JObject::from(env.new_string(apps.join(","))?),
            None => JObject::null(),
        };
        env.call_static_method(
            class,
            "openTun",
            "(Ljava/lang/String;ILjava/lang/String;ILjava/lang/String;)I",
            &[
                JValue::Object(&address),
                JValue::Int(prefix.into()),
                JValue::Object(&dns),
                JValue::Int(mtu.into()),
                JValue::Object(&apps),
            ],
        )?
        .i()
    })?;

    if fd < 0 {
        bail!("VpnBridge.openTun returned invalid fd {fd}");
    }
    Ok(fd)
}

/// Stops the VPN service, which removes its notification. The VPN interface itself goes away when the TUN fd is closed.
pub fn close_tun() -> Result<()> {
    with_bridge(|env, class| env.call_static_method(class, "closeTun", "()V", &[])?.v())
}

/// App private files directory (`Context.getFilesDir()`).
pub fn app_dir() -> Result<PathBuf> {
    let dir = with_bridge(|env, class| {
        let value = env
            .call_static_method(class, "appDir", "()Ljava/lang/String;", &[])?
            .l()?;
        Ok(String::from(env.get_string(&JString::from(value))?))
    })?;
    Ok(PathBuf::from(dir))
}

/// DNS servers of the network underneath the VPN, `None` when there is no network.
pub fn dns_servers() -> Result<Option<Vec<IpAddr>>> {
    let servers = with_bridge(|env, class| {
        let value = env
            .call_static_method(class, "dnsServers", "()Ljava/lang/String;", &[])?
            .l()?;
        if value.is_null() {
            return Ok(None);
        }
        Ok(Some(String::from(env.get_string(&JString::from(value))?)))
    })?;

    Ok(servers.map(|servers| {
        servers
            .split(',')
            .filter(|ip| !ip.is_empty())
            .filter_map(|ip| {
                ip.parse()
                    .inspect_err(|err| tracing::warn!("invalid DNS server address {}: {}", ip, err))
                    .ok()
            })
            .collect()
    }))
}

/// Calls `f` with an attached JNI env and the `VpnBridge` class. Java exceptions are converted to errors.
pub fn with_bridge<T>(f: impl FnOnce(&mut JNIEnv, &JClass) -> jni::errors::Result<T>) -> Result<T> {
    let jni = JNI
        .get()
        .ok_or_else(|| anyhow!("JNI not initialized, VpnBridge.init() must be called first"))?;
    // rust threads never return to Java, so they stay attached and local refs are released via local frames
    let mut env = jni.vm.attach_current_thread_permanently()?;
    let class: &JClass = jni.bridge.as_obj().into();

    match env.with_local_frame(LOCAL_FRAME_CAPACITY, |env| f(env, class)) {
        Ok(value) => Ok(value),
        Err(jni::errors::Error::JavaException) => Err(anyhow!("{}", take_exception(&mut env))),
        Err(err) => Err(err.into()),
    }
}

fn take_exception(env: &mut JNIEnv) -> String {
    let Ok(exception) = env.exception_occurred() else {
        return "unknown Java exception".to_string();
    };
    let _ = env.exception_clear();
    env.call_method(&exception, "toString", "()Ljava/lang/String;", &[])
        .and_then(|value| value.l())
        .and_then(|value| env.get_string(&JString::from(value)).map(String::from))
        .unwrap_or_else(|_| "Java exception".to_string())
}
