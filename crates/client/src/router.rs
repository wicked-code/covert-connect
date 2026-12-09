use anyhow::{Result, anyhow, bail};
use arc_swap::ArcSwap;
use std::{
    net::SocketAddr,
    path::Path,
    sync::{
        Arc,
        atomic::{AtomicBool, AtomicU64, Ordering},
    },
};
use sys_process::{Protocol, process_path_by_connection};
use tokio::{
    io::{AsyncRead, AsyncWriteExt},
    time::Duration,
};

use rand::prelude::*;
use rand::{
    SeedableRng,
    rngs::{StdRng, SysRng},
};

use crate::{
    egress::{Egress, StreamType},
    protocol::{self, DataProtocol},
    router_table::{RouteResult, RouterTable, ServerContext},
    server_connection_info::ServerConnectInfo,
    streams::ttfb_stream::TtfbStream,
    utils::cancel_watcher::{CancelWatcher, CancellableTaskHandle},
};
use crypto::config::ProtocolConfig;

const MAX_CANCEL_WAIT_SECS: Duration = Duration::from_secs(10);

pub struct Router {
    egress: Arc<Egress>,
    no_direct: AtomicBool,
    table: ArcSwap<RouterTable>,
    cancel_watcher: CancelWatcher,
}

impl Router {
    pub fn new(egress: Arc<Egress>) -> Arc<Self> {
        Arc::new(Router {
            egress,
            no_direct: AtomicBool::new(false),
            table: ArcSwap::new(RouterTable::new()),
            cancel_watcher: CancelWatcher::new(),
        })
    }

    pub async fn cancel_all(&self) {
        self.cancel_watcher.wait_for_shutdown(MAX_CANCEL_WAIT_SECS).await;
    }

    pub fn reset_cancel(&self) {
        self.cancel_watcher.reset();
    }

    pub fn set_no_direct(&self, no_direct: bool) {
        self.no_direct.store(no_direct, Ordering::Relaxed);
    }

    pub fn update_table(&self, new_table: Arc<RouterTable>) {
        self.table.store(new_table);
    }

    /// Apps allowed into the VPN, `None` = all apps (All mode).
    #[cfg(target_os = "android")]
    pub fn vpn_apps(&self) -> Option<Vec<String>> {
        let apps = self.table.load().apps();
        if self.no_direct.load(Ordering::Relaxed) || apps.is_empty() {
            None
        } else {
            Some(apps)
        }
    }

    pub async fn get_server_protocol(&self, host: &str, key: &str) -> Result<ProtocolConfig> {
        let conn_cfg = ServerConnectInfo::new(host, key, &self.egress).await?;

        match self
            .egress
            .connect_with_upgrade(conn_cfg.address, host, &conn_cfg.url_path)
            .await?
        {
            StreamType::TcpStream(stream) => protocol::get_server_protocol(stream, key).await,
            StreamType::UpgradeStream(stream) => protocol::get_server_protocol(stream, key).await,
        }
    }

    pub async fn get_ttfb(&self, host: &str, domain: &str) -> Result<usize> {
        let server = self
            .table
            .load()
            .server_by_host(host)
            .ok_or_else(|| anyhow!("host not found"))?;

        let ttfb = Arc::new(AtomicU64::new(0));
        let req_stream = TtfbStream::new(ttfb.clone());

        let rng = StdRng::try_from_rng(&mut SysRng).unwrap();
        let endpoint = domain.to_owned() + ":80";
        self.start_tunnel_with_server(req_stream, DataProtocol::Tcp, &endpoint, server, rng)
            .await?;

        Ok(ttfb.load(Ordering::Relaxed) as usize)
    }

    pub async fn start_tunnel(
        &self,
        client: impl AsyncWriteExt + Unpin + AsyncRead,
        data_protocol: DataProtocol,
        target_host: &str,
        client_addr: SocketAddr,
        target_addr: SocketAddr,
    ) -> Result<Option<(impl AsyncWriteExt + Unpin + AsyncRead, CancellableTaskHandle)>> {
        let mut rng = StdRng::try_from_rng(&mut SysRng).unwrap();

        let (protocol_str, search_protocol) = match data_protocol {
            DataProtocol::Tcp => (String::from(""), Protocol::TCP),
            DataProtocol::Udp => (String::from("(UDP)"), Protocol::UDP),
            DataProtocol::Icmp => (String::from("(ICMP)"), Protocol::UDP),
        };
        let (process_name, process_path) = match process_path_by_connection(client_addr, target_addr, search_protocol) {
            Ok(process_path) => (
                Path::new(&process_path)
                    .file_name()
                    .unwrap_or_default()
                    .to_string_lossy()
                    .into_owned(),
                process_path,
            ),
            Err(_) => (String::new(), String::from("unknown")),
        };

        if let Some(server) = self.select_server(target_host, &process_name, &mut rng) {
            tracing::info!("{} connecting to {}{}", process_path, target_host, protocol_str);
            self.start_tunnel_with_server(client, data_protocol, target_host, server.clone(), rng)
                .await
                .inspect_err(|_| server.state.counter.lock().inc_err())?;
            Ok(None)
        } else if self.no_direct.load(Ordering::Relaxed) {
            // All mode must never fall back to direct, e.g. while servers are not resolved yet
            bail!("no server available for {target_host}, direct connections are not allowed in All mode");
        } else {
            tracing::info!("{} direct connecting to {}{}", process_path, target_host, protocol_str);
            Ok(Some((client, self.cancel_watcher.create_handle())))
        }
    }

    async fn start_tunnel_with_server(
        &self,
        client: impl AsyncWriteExt + Unpin + AsyncRead,
        data_protocol: DataProtocol,
        target_host: &str,
        server: Arc<ServerContext>,
        rng: impl CryptoRng,
    ) -> Result<()> {
        if server.address.to_string() == target_host {
            bail!("target host {} is same as server address, aborting", target_host);
        }
        match self
            .egress
            .connect_with_upgrade(server.address, &server.host, &server.url_path)
            .await?
        {
            StreamType::TcpStream(stream) => {
                protocol::process_tunnel(
                    stream,
                    client,
                    data_protocol,
                    target_host,
                    rng,
                    &server.protocol,
                    server.state.clone(),
                    self.cancel_watcher.create_handle(),
                )
                .await
            }
            StreamType::UpgradeStream(stream) => {
                protocol::process_tunnel(
                    stream,
                    client,
                    data_protocol,
                    target_host,
                    rng,
                    &server.protocol,
                    server.state.clone(),
                    self.cancel_watcher.create_handle(),
                )
                .await
            }
        }
        .or_else(|err| match err.downcast_ref::<std::io::Error>() {
            // rutls may return https://docs.rs/rustls/latest/rustls/manual/_03_howto/index.html#unexpected-eof
            // ignore unexpected-eof it's not a problem in our case
            Some(io_err) if io_err.kind() == std::io::ErrorKind::UnexpectedEof => Ok(()),
            _ => Err(err),
        })
    }

    pub fn select_server(
        &self,
        target_host: &str,
        process_name: &str,
        mut rng: impl CryptoRng,
    ) -> Option<Arc<ServerContext>> {
        let table = self.table.load();
        let mut route = table.servers_by_process(process_name);

        // Android: app list is applied on start VPN
        // only apply app routing if specific server selected for app
        #[cfg(target_os = "android")]
        if let RouteResult::Direct = route {
            route = RouteResult::NoRoute;
        }

        if let RouteResult::NoRoute = route {
            // prepare domain filter
            let mut domain = target_host.to_owned();
            if let Some(port_pos) = target_host.rfind(':') {
                domain.truncate(port_pos);
            }

            let mut domain_variants = Vec::new();
            let mut accumulated = String::with_capacity(domain.len());
            let parts = domain.split('.').rev();
            for part in parts {
                accumulated.insert_str(0, part);
                domain_variants.push(accumulated.clone());
                accumulated.insert(0, '.');
            }

            // select server by domain
            for domain in domain_variants.iter().rev() {
                // any server, try check domain
                route = table.servers_by_domain(domain);
                match route {
                    RouteResult::NoRoute => {}
                    _ => break,
                };
            }
        }

        let servers = match route {
            RouteResult::Servers(servers) => servers,
            RouteResult::Direct => {
                if self.no_direct.load(Ordering::Relaxed) {
                    table.servers()
                } else {
                    return None;
                }
            } // direct route, no server
            RouteResult::NoRoute => table.servers(), // no route, try any server
        };

        if servers.is_empty() {
            return None;
        }

        let mut total_weight = 0_usize;
        let mut unweighted_count = 0_usize;
        for srv in servers.iter() {
            if let Some(weight) = srv.weight
                && weight > 0
            {
                total_weight += weight as usize;
            } else {
                unweighted_count += 1;
            }
        }

        let srv_count = servers.len();
        let avr_weight = if total_weight > 0 {
            total_weight / (srv_count - unweighted_count)
        } else {
            100_usize.checked_div(unweighted_count)?
        };

        let rnd_val = rng.random_range(0..avr_weight * srv_count);

        let mut result = None;
        let mut cur_weight = 0_usize;
        for srv in servers.into_iter() {
            cur_weight += srv.weight.unwrap_or(avr_weight as u8) as usize;

            if cur_weight >= rnd_val {
                return Some(srv);
            } else if result.is_none() {
                result = Some(srv);
            }
        }

        result
    }
}
