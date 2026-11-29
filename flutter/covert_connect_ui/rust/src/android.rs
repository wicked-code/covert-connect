use jni::{
    JavaVM,
    sys::{JNI_ERR, JNI_VERSION_1_6, jint},
};
use std::ffi::c_void;

/// Called by `System.loadLibrary` from Kotlin `VpnBridge.init()`.
#[unsafe(no_mangle)]
pub extern "system" fn JNI_OnLoad(vm: JavaVM, _reserved: *mut c_void) -> jint {
    match sys_net::init_jni(vm) {
        Ok(()) => JNI_VERSION_1_6,
        Err(err) => {
            eprintln!("covert-connect JNI_OnLoad failed: {err:?}");
            JNI_ERR
        }
    }
}
