mod vpn_bridge;

use std::net::{IpAddr, Ipv4Addr, Ipv6Addr};

use anyhow::Result;

use crate::{DefaultIf, NoInterfaceFoundError};

pub use jni;
pub use vpn_bridge::{app_dir, close_tun, has_vpn_consent, init_jni, open_tun, protect_socket, with_bridge};

/// Egress sockets are protected from the VPN rather than bound to an interface,
/// so only the DNS servers of the network underneath the VPN are reported.
pub fn find_default_if() -> Result<DefaultIf> {
    let dns = vpn_bridge::dns_servers()?.ok_or(NoInterfaceFoundError)?;
    Ok(DefaultIf {
        ipv4: IpAddr::V4(Ipv4Addr::UNSPECIFIED),
        ipv6: IpAddr::V6(Ipv6Addr::UNSPECIFIED),
        dns,
    })
}

pub async fn flush_system_dns_cache() -> Result<()> {
    Ok(())
}

pub async fn setup_dns(utun_name: &str, dns_ip: IpAddr) -> Result<()> {
    Ok(())
}
