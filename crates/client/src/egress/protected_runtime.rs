use hickory_net::runtime::{RuntimeProvider, TokioHandle, TokioRuntimeProvider, TokioTime, iocompat::AsyncIoTokioAsStd};
use std::{future::Future, io, net::SocketAddr, pin::Pin, time::Duration};
use tokio::net::{TcpSocket, TcpStream, UdpSocket};

const CONNECT_TIMEOUT: Duration = Duration::from_secs(5);

/// hickory runtime that protects every resolver socket, so queries to upstream DNS servers don't loop into our VPN.
#[derive(Clone, Default)]
pub struct ProtectedRuntimeProvider(TokioRuntimeProvider);

impl RuntimeProvider for ProtectedRuntimeProvider {
    type Handle = TokioHandle;
    type Timer = TokioTime;
    type Udp = UdpSocket;
    type Tcp = AsyncIoTokioAsStd<TcpStream>;

    fn create_handle(&self) -> Self::Handle {
        self.0.create_handle()
    }

    fn connect_tcp(
        &self,
        server_addr: SocketAddr,
        bind_addr: Option<SocketAddr>,
        wait_for: Option<Duration>,
    ) -> Pin<Box<dyn Send + Future<Output = io::Result<Self::Tcp>>>> {
        Box::pin(async move {
            let socket = if server_addr.is_ipv4() {
                TcpSocket::new_v4()
            } else {
                TcpSocket::new_v6()
            }?;
            sys_net::protect_socket(&socket)?;
            if let Some(bind_addr) = bind_addr {
                socket.bind(bind_addr)?;
            }
            socket.set_nodelay(true)?;

            match tokio::time::timeout(wait_for.unwrap_or(CONNECT_TIMEOUT), socket.connect(server_addr)).await {
                Ok(Ok(stream)) => Ok(AsyncIoTokioAsStd(stream)),
                Ok(Err(err)) => Err(err),
                Err(_) => Err(io::Error::new(io::ErrorKind::TimedOut, "TCP connect timed out")),
            }
        })
    }

    fn bind_udp(
        &self,
        local_addr: SocketAddr,
        _server_addr: SocketAddr,
    ) -> Pin<Box<dyn Send + Future<Output = io::Result<Self::Udp>>>> {
        Box::pin(async move {
            let socket = UdpSocket::bind(local_addr).await?;
            sys_net::protect_socket(&socket)?;
            Ok(socket)
        })
    }
}
