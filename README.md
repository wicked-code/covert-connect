# Covert Connect

> [!WARNING]
> Protocol is not finalized yet. Client and server must have the same version.

For now is just a pet project...

## Server setup

Quick install on a fresh VPS, as root (`server`, `hop` or `client`, optionally `--branch BRANCH`):

```sh
curl -fsSL https://raw.githubusercontent.com/wicked-code/covert-connect/master/scripts/install.sh | sudo bash -s -- server
```

`scripts/install.sh` clones the repository to `/opt/covert-connect` (or updates it, run it again to update) and runs the setup script below. Or clone the repository yourself and run as root:

- `scripts/setup-server.sh` sets up a server: build tools + Rust, `cc-server` with a new key, systemd service, network tweaks and optional nginx + HTTPS (Let's Encrypt). It prints the `cc://` URI for the client at the end.
- `scripts/setup-client.sh` sets up `cc-client` as the `covert-connect-client` service on Linux: asks for the server URI (or host and key) and the mode (`all` or `smart`). On a host that accepts inbound connections (ssh, web) answer yes to keep their replies out of the tunnel: `cc-client` routes everything into its tun, so replies would go there too and the connections hang. `reply-routing.sh` (installed as `cc-reply-routing`, runs before the service starts) adds policy rules: packets from the addresses of the default interface use the original default route.
- `scripts/setup-hop-server.sh` sets up a hop: `client -> this server -> upstream server -> target`. It asks for the upstream server URI (or host and key), runs `setup-server.sh` and `setup-client.sh` (mode `all`, with reply routing). `cc-server` connects from a dedicated address (`egress` in `server.yaml`) and `hop-routing.sh` (installed as `cc-hop-routing`, runs before `cc-server` starts) routes packets from this address only into the `cc-client` tun, if `cc-client` is down they hit an `unreachable` route: client traffic never goes directly. `cc-server` resolves names through the `systemd-resolved` stub (bind mounted over its `/etc/resolv.conf`), i.e. through `cc-client`'s DNS: answers are local and the upstream server resolves the real names. IPv6 targets are refused by `cc-server` (no IPv6 egress address).

All scripts are safe to re-run, e.g. to update after `git pull`.

## Roadmap

- Add support for mobile devices
- Smarter load balancing: stick with the selected server if its ping is significantly better. Optionally, also monitor throughput—if it becomes too high, allow switching to other servers.
- Manage users (separate keys, restrict throughput, block) with web interface (docker image).

## Known issues

- SSH connections may disconnect after 1 minute. Because the project performs OSI Layer 3 to Layer 4 translation, it is difficult to detect and apply the correct TCP keepalive settings used by each system. As a workaround, configure SSH keepalive in your .ssh/config:
  
    ```sshconfig
    Host *
       ServerAliveInterval 30
       ServerAliveCountMax 3
    ```
