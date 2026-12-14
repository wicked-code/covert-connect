use arc_swap::ArcSwapOption;
use chrono::Utc;
use parking_lot::Mutex;
use sntpc::{NtpContext, NtpResult, StdTimestampGen, fraction_to_milliseconds, get_time};
use sntpc_net_tokio::UdpSocketWrapper;
use std::{
    net::SocketAddr,
    sync::Arc,
    time::{Duration, Instant},
};
use tokio::{
    net::{UdpSocket, lookup_host},
    sync::Notify,
    time::{sleep, timeout},
};
use tokio_util::sync::CancellationToken;

use crate::egress::Egress;

const NTP_PORT: u16 = 123;
const MAX_OFFSET_US: i64 = 5_000_000; // 5 seconds in microseconds
const MAX_OFFSET_MS: i64 = MAX_OFFSET_US / 1000;
const UPDATE_TIME_WAIT: Duration = Duration::from_secs(5);
const UPDATE_TIME_INTERVAL: Duration = Duration::from_mins(30);
const NTP_QUERY_TIMEOUT: Duration = Duration::from_secs(1);

const SERVERS: &[&str] = &[
    "time.google.com",
    "time.cloudflare.com",
    "time.windows.com",
    "time.apple.com",
    "pool.ntp.org",
];

pub struct AppClock {
    cancel_token: CancellationToken,
    task: tokio::task::JoinHandle<()>,
}

struct AppClockData {
    clock: Instant,
    sys_time: i64,
    ntp_time: Option<i64>,
}

static APP_CLOCK_DATA: ArcSwapOption<AppClockData> = ArcSwapOption::const_empty();
static APP_CLOCK_TASK: Mutex<Option<AppClock>> = Mutex::new(None);
static FORCE_SYNC: Notify = Notify::const_new();

impl AppClock {
    pub async fn start(egress: Arc<Egress>) {
        let cancel_token = CancellationToken::new();
        let token_clone = cancel_token.clone();
        let task = tokio::spawn(async move {
            loop {
                tokio::select! {
                    _ = token_clone.cancelled() => break,
                    _ = sync(&egress) => {},
                }

                // do not sync too often if network is down
                tokio::select! {
                    _ = token_clone.cancelled() => break,
                    _ = sleep(UPDATE_TIME_WAIT) => {},
                }

                tokio::select! {
                    _ = token_clone.cancelled() => break,
                    _ = FORCE_SYNC.notified() => {}
                    _ = sleep(UPDATE_TIME_INTERVAL) => {},
                }
            }
        });
        let old = APP_CLOCK_TASK.lock().replace(AppClock { cancel_token, task });
        Self::stop_internal(old).await;
    }

    pub async fn stop() {
        let app_clock = APP_CLOCK_TASK.lock().take();
        Self::stop_internal(app_clock).await;
        APP_CLOCK_DATA.store(None);
    }

    async fn stop_internal(app_clock: Option<AppClock>) {
        if let Some(AppClock { cancel_token, mut task }) = app_clock {
            cancel_token.cancel();
            if timeout(UPDATE_TIME_WAIT, &mut task).await.is_err() {
                tracing::warn!("Time sync task did not stop within {:?}, aborting", UPDATE_TIME_WAIT);
                task.abort();
            }
        }
    }

    pub fn timestamp_millis() -> i64 {
        let now = Utc::now().timestamp_millis();

        let app_clock = APP_CLOCK_DATA.load();
        let Some(app_clock) = &*app_clock else {
            return now;
        };

        let elapsed_system = now - app_clock.sys_time;
        let elapsed_instant = app_clock.clock.elapsed().as_millis() as i64;
        if (elapsed_instant - elapsed_system).abs() > MAX_OFFSET_MS {
            FORCE_SYNC.notify_one();
        }

        app_clock.ntp_time.map_or(now, |t| t + elapsed_instant)
    }
}

async fn sync(egress: &Egress) {
    let Some(resp) = query(egress).await else {
        return;
    };
    let ntp_time = (resp.offset.abs() > MAX_OFFSET_US).then(|| {
        let subsec_ms = i64::from(fraction_to_milliseconds(resp.sec_fraction()));
        let half_roundtrip = (resp.roundtrip / 1000 / 2) as i64;
        (resp.sec() as i64) * 1_000 + subsec_ms + half_roundtrip
    });
    APP_CLOCK_DATA.store(Some(Arc::new(AppClockData {
        clock: Instant::now(),
        ntp_time: ntp_time,
        sys_time: Utc::now().timestamp_millis(),
    })));
}

async fn query(egress: &Egress) -> Option<NtpResult> {
    for &server in SERVERS {
        let direct = query_direct(server, egress);
        let default = query_default(server);
        tokio::pin!(direct, default);

        let res = tokio::select! {
            res = &mut direct => match res {
                Some(res) => Some(res),
                None => default.await,
            },
            res = &mut default => match res {
                Some(res) => Some(res),
                None => direct.await,
            },
        };
        if let Some(time) = res {
            return Some(time);
        }
    }

    tracing::error!("Failed to query NTP servers");
    None
}

async fn query_default(server: &str) -> Option<NtpResult> {
    let addrs = lookup_host((server, NTP_PORT)).await.ok()?;
    for addr in addrs {
        let Ok(socket) = UdpSocket::bind(if addr.is_ipv6() { "[::]:0" } else { "0.0.0.0:0" }).await else {
            continue;
        };
        if let Some(resp) = query_raw(socket, addr, server).await {
            return Some(resp);
        }
    }
    None
}

async fn query_direct(server: &str, egress: &Egress) -> Option<NtpResult> {
    let ip = match egress.lookup_host(server).await {
        Ok(Some(ip)) => ip,
        Ok(None) => return None,
        Err(_) => {
            tracing::debug!("Failed to resolve host {} via egress", server);
            return None;
        }
    };
    let socket = egress.bind_udp(ip.is_ipv6()).await.ok()?;
    query_raw(socket, SocketAddr::new(ip, NTP_PORT), server).await
}

async fn query_raw(socket: UdpSocket, addr: SocketAddr, server: &str) -> Option<NtpResult> {
    let socket = UdpSocketWrapper::from(socket);
    let ntp_context = NtpContext::new(StdTimestampGen::default());
    match timeout(NTP_QUERY_TIMEOUT, get_time(addr, &socket, ntp_context)).await {
        Ok(Ok(resp)) => return Some(resp),
        Ok(Err(e)) => {
            tracing::debug!("Failed to query NTP server {}: {:?}", server, e);
        }
        Err(_) => {
            tracing::debug!("Timeout querying NTP server {}", server);
        }
    }

    None
}
