use jni::{
    JNIEnv, JavaVM, NativeMethod,
    objects::{JClass, JString},
    sys::{JNI_ERR, JNI_VERSION_1_6, jint},
};
use std::ffi::c_void;

/// Called by `System.loadLibrary` from Kotlin `VpnBridge.init()`.
#[unsafe(no_mangle)]
pub extern "system" fn JNI_OnLoad(vm: JavaVM, _reserved: *mut c_void) -> jint {
    let natives = [NativeMethod {
        name: "nativeSwitchOff".into(),
        sig: "(Ljava/lang/String;)V".into(),
        fn_ptr: native_switch_off as *mut c_void,
    }];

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
