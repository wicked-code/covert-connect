use jni::{
    JNIEnv, JavaVM, NativeMethod,
    objects::{JClass, JString},
    sys::{JNI_ERR, JNI_VERSION_1_6, jint, jstring},
};
use std::ffi::c_void;

/// Called by `System.loadLibrary` from Kotlin `VpnBridge.init()`.
#[unsafe(no_mangle)]
pub extern "system" fn JNI_OnLoad(vm: JavaVM, _reserved: *mut c_void) -> jint {
    let natives = [
        NativeMethod {
            name: "nativeSwitchOff".into(),
            sig: "(Ljava/lang/String;)V".into(),
            fn_ptr: native_switch_off as *mut c_void,
        },
        NativeMethod {
            name: "nativeNotificationText".into(),
            sig: "()Ljava/lang/String;".into(),
            fn_ptr: native_notification_text as *mut c_void,
        },
    ];

    match sys_net::init_jni(vm, &natives) {
        Ok(()) => JNI_VERSION_1_6,
        Err(err) => {
            eprintln!("covert-connect JNI_OnLoad failed: {err:?}");
            JNI_ERR
        }
    }
}

/// `VpnBridge.nativeSwitchOff(reason)`: the VPN was revoked by the system or disconnected from the notification.
extern "system" fn native_switch_off(mut env: JNIEnv, _class: JClass, reason: JString) {
    let reason = env
        .get_string(&reason)
        .map(String::from)
        .unwrap_or_else(|_| "unknown reason".to_string());
    crate::mobile_client::switch_off(reason);
}

extern "system" fn native_notification_text(env: JNIEnv, _class: JClass) -> jstring {
    use client::client::ClientState;

    let Some((mode, rx, tx)) = crate::mobile_client::vpn_status() else {
        return std::ptr::null_mut();
    };
    let mode = match mode {
        ClientState::Smart => "Smart",
        ClientState::All => "All",
        ClientState::Off => return std::ptr::null_mut(),
    };
    env.new_string(format!("{mode} · ↓ {}  ↑ {}", data_size(rx), data_size(tx)))
        .map(JString::into_raw)
        .unwrap_or_default()
}

// Match toDataSize in lib/src/utils/text_utils.dart.
fn data_size(mut bytes: u64) -> String {
    for unit in ["B", "kB", "MB", "GB"] {
        if bytes < 1000 {
            return format!("{bytes} {unit}");
        }
        bytes /= 1000;
    }
    format!("{bytes} TB")
}
