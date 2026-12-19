//! The in-process client on mobile is process-wide.
//!
//! On Android the process outlives the Flutter UI while the VPN is up (the system keeps the VPN service bound),
//! so a reopened UI must attach to the running client instead of starting a second one.

use anyhow::{Result, bail};
use client::{client::Client, log::init_trace_log};
use std::{path::PathBuf, sync::Arc};
use tokio::{runtime::Handle, sync::OnceCell};

struct SharedClient {
    client: Arc<Client>,
    // FRB's runtime, so callbacks from Java threads can run async client code
    runtime: Handle,
}

static SHARED: OnceCell<SharedClient> = OnceCell::const_new();

/// Returns the process-wide client, creating it on the first call. A failed start is retried by the next call.
pub async fn get_or_start() -> Result<Arc<Client>> {
    let shared = SHARED.get_or_try_init(start).await?;
    Ok(shared.client.clone())
}

async fn start() -> Result<SharedClient> {
    let config_dir = config_dir()?;

    if let Err(err) = init_trace_log("cc-client-ui") {
        println!("Failed to initialize trace log: {:?}", err);
        bail!("Failed to initialize trace log: {:?}", err);
    }

    let client = Client::new(config_dir.join("config.toml"));
    client.initialize().await?;

    // VPN consent can be lost while the app isn't running (another VPN app was used, app data cleared), then no revoke
    // callback reaches us. Handle it like a revoke: switch off, the user turns the VPN on again from the UI.
    #[cfg(target_os = "android")]
    if client.get_state().await != client::client::ClientState::Off && !sys_net::has_vpn_consent()? {
        tracing::info!("VPN permission is missing, switching off");
        client.set_state(client::client::ClientState::Off).await;
    }

    let serve_client = client.clone();
    flutter_rust_bridge::spawn(async move {
        if let Err(err) = serve_client.serve().await {
            tracing::error!("serve: {:?}", err);
        }
    });

    Ok(SharedClient {
        client,
        runtime: Handle::current(),
    })
}

#[cfg(target_os = "android")]
fn config_dir() -> Result<PathBuf> {
    let app_dir = sys_net::app_dir()?;
    client::log::set_log_dir(app_dir.join("logs"))?;
    Ok(app_dir)
}

#[cfg(target_os = "ios")]
fn config_dir() -> Result<PathBuf> {
    use anyhow::anyhow;

    Ok(directories::ProjectDirs::from("com", "wicked-code", "covert-connect")
        .ok_or_else(|| anyhow!("Failed to get config directory"))?
        .config_dir()
        .to_path_buf())
}

/// Skip this notification update if either read would block Android's main thread.
#[cfg(target_os = "android")]
pub fn vpn_status() -> Option<(client::client::ClientState, u64, u64)> {
    use futures_util::FutureExt;
    use std::sync::atomic::Ordering;

    let client = &SHARED.get()?.client;
    let mode = client.get_state().now_or_never()?;
    let mut rx = 0u64;
    let mut tx = 0u64;
    for server in client.get_servers().now_or_never()? {
        rx = rx.saturating_add(server.state.rx_total.load(Ordering::Relaxed));
        tx = tx.saturating_add(server.state.tx_total.load(Ordering::Relaxed));
    }
    Some((mode, rx, tx))
}

/// Switches the VPN off on a request from the system or the notification, not from the UI.
#[cfg(target_os = "android")]
pub fn switch_off(reason: String) {
    let Some(shared) = SHARED.get() else {
        return;
    };

    let client = shared.client.clone();
    shared.runtime.spawn(async move {
        tracing::info!("switching off: {}", reason);
        client.set_state(client::client::ClientState::Off).await;
    });
}
