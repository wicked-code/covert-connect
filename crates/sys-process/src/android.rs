use anyhow::{Result, anyhow};
use std::net::SocketAddr;
use sys_net::jni::objects::{JString, JValue};

use crate::Protocol;

/// Package name of the app that owns the connection (`ConnectivityManager.getConnectionOwnerUid`),
/// "uid N" when the package isn't visible to us. Works only for connections inside our VPN.
pub fn process_path_by_connection(local: SocketAddr, remote: SocketAddr, protocol: Protocol) -> Result<String> {
    let owner = sys_net::with_bridge(|env, class| {
        let local_ip = env.new_string(local.ip().to_string())?;
        let remote_ip = env.new_string(remote.ip().to_string())?;
        let value = env
            .call_static_method(
                class,
                "connectionOwner",
                "(ZLjava/lang/String;ILjava/lang/String;I)Ljava/lang/String;",
                &[
                    JValue::Bool((protocol == Protocol::TCP).into()),
                    JValue::Object(&local_ip),
                    JValue::Int(local.port().into()),
                    JValue::Object(&remote_ip),
                    JValue::Int(remote.port().into()),
                ],
            )?
            .l()?;
        if value.is_null() {
            return Ok(None);
        }
        Ok(Some(String::from(env.get_string(&JString::from(value))?)))
    })?;

    owner.ok_or_else(|| anyhow!("no owner found for {local} -> {remote}"))
}
