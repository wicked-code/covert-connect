#!/usr/bin/env bash
# One-shot setup of cc-client as a service on Linux:
# build tools + Rust, cc-client, covert-connect-client service, a server and the routing mode.
# Optionally keeps replies to inbound connections (ssh, web) out of the tunnel, servers need it.
# Safe to re-run. Unattended: set CC_SERVER_URI, CC_CLIENT_STATE (all|smart) and CC_REPLY_ROUTING (1|0).
set -euo pipefail

SCRIPT_DIR=$( cd "$( dirname "$0" )" && pwd )
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

require_root

CLIENT_UNIT=covert-connect-client
CLIENT_DROPIN_DIR=/etc/systemd/system/$CLIENT_UNIT.service.d
REPLY_ROUTING=/usr/local/sbin/cc-reply-routing

# Ask everything first, so the rest can run unattended.
if [[ -n ${CC_SERVER_URI-} ]]; then
	SERVER_URI=$CC_SERVER_URI
else
	ask_server_uri "Server URI or host"
fi
[[ $SERVER_URI == cc://* ]] || die "Invalid server URI: $SERVER_URI"
# host as cc-client stores it, needed to replace the server on re-run
SERVER_HOST=${SERVER_URI#cc://}
SERVER_HOST=${SERVER_HOST%%[?/]*}

STATE=${CC_CLIENT_STATE-}
if [[ -z $STATE ]]; then
	ask STATE "Route all traffic through the server (all) or only blocked sites (smart)" all
fi
[[ $STATE == all || $STATE == smart ]] || die "Expected 'all' or 'smart', got: $STATE"

USE_REPLY_ROUTING=${CC_REPLY_ROUTING-}
if [[ -z $USE_REPLY_ROUTING ]]; then
	USE_REPLY_ROUTING=0
	if confirm "Does this host accept inbound connections (ssh, web)? Keep their replies out of the tunnel" y; then
		USE_REPLY_ROUTING=1
	fi
fi

info "Installing prerequisites"
# cc-client sets the tun DNS with resolvectl
if ! command -v resolvectl >/dev/null 2>&1; then
	echo "systemd-resolved is required by cc-client, installing..."
	pkg_install systemd-resolved
fi
systemctl enable --now systemd-resolved
ensure_build_tools
ensure_cargo
enable_ntp

# the binary can't be replaced while it's running, also DIRECT_IP must not be the server's IP
systemctl stop "$CLIENT_UNIT" 2>/dev/null || true
DIRECT_IP=$(public_ip)

info "Building cc-client"
build_and_install cc-client

info "Installing $CLIENT_UNIT service"
install -m 0644 "$REPO_DIR/conf/$CLIENT_UNIT.service" "/etc/systemd/system/$CLIENT_UNIT.service"
if (( USE_REPLY_ROUTING )); then
	install -m 0755 "$SCRIPT_DIR/reply-routing.sh" "$REPLY_ROUTING"
	mkdir -p "$CLIENT_DROPIN_DIR"
	cat >"$CLIENT_DROPIN_DIR/reply-routing.conf" <<EOF
# setup-client.sh: keep replies to inbound connections (ssh, web) out of the tunnel
[Service]
ExecStartPre=$REPLY_ROUTING up
ExecStopPost=$REPLY_ROUTING down
EOF
elif [[ -f $CLIENT_DROPIN_DIR/reply-routing.conf ]]; then
	rm -f "$CLIENT_DROPIN_DIR/reply-routing.conf"
	"$REPLY_ROUTING" down 2>/dev/null || true
fi
systemctl daemon-reload
systemctl enable "$CLIENT_UNIT"
systemctl restart "$CLIENT_UNIT"
wait_client_api

info "Adding server $SERVER_HOST"
cc-client del "$SERVER_HOST" >/dev/null 2>&1 || true
cc-client add "$SERVER_URI"
cc-client state "$STATE"

if [[ $STATE == all ]]; then
	info "Checking outbound IP"
	sleep 3
	TUNNEL_IP=$(public_ip)
	echo "Direct IP:  ${DIRECT_IP:-unknown}"
	echo "Via server: ${TUNNEL_IP:-unknown}"
	if [[ -z $TUNNEL_IP ]]; then
		warn "Could not reach the internet through the server, see: journalctl -u $CLIENT_UNIT and /tmp/cc-client.log"
	elif [[ $TUNNEL_IP == "$DIRECT_IP" ]]; then
		warn "Outbound IP didn't change, traffic doesn't go through the server."
	else
		ok "Traffic goes through the server."
	fi
fi

info "Client is ready"
echo "Manage it with: cc-client list | add | del | state all|smart|off"
