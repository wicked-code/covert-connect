#!/usr/bin/env bash
# One-shot setup of a hop server: this host runs cc-server for clients and
# cc-client that forwards cc-server's outbound traffic to an upstream server:
#   client -> this server -> upstream server -> target
# Runs setup-server.sh and setup-client.sh ("all" mode, replies to inbound connections bypass the tunnel),
# then makes cc-server connect from a dedicated address that is routed only into the cc-client tunnel
# (hop-routing.sh): client traffic goes through the upstream server or nowhere.
set -euo pipefail

SCRIPT_DIR=$( cd "$( dirname "$0" )" && pwd )
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

require_root

CLIENT_UNIT=covert-connect-client
SERVER_CONFIG=/etc/covert-connect/server.yaml
SERVER_DROPIN_DIR=/etc/systemd/system/covert-connect.service.d
HOP_ROUTING=/usr/local/sbin/cc-hop-routing
HOP_SRC=$(bash "$SCRIPT_DIR/hop-routing.sh" src)
RESOLVED_STUB=/run/systemd/resolve/stub-resolv.conf

info "Upstream server (the next hop)"
ask_server_uri "Upstream server URI or host"

# setup-server.sh prints this host's direct IP, the client must not run
systemctl stop "$CLIENT_UNIT" 2>/dev/null || true
DIRECT_IP=$(public_ip)

bash "$SCRIPT_DIR/setup-server.sh"

info "Routing cc-server's outbound traffic only through cc-client"
if grep -Eq '^egress:' "$SERVER_CONFIG" && ! grep -Fq "\"$HOP_SRC\"" "$SERVER_CONFIG"; then
	die "$SERVER_CONFIG already sets 'egress', remove it and re-run."
fi
if ! grep -Eq '^egress:' "$SERVER_CONFIG"; then
	# the file may not end with a new line
	[[ -z $(tail -c 1 "$SERVER_CONFIG") ]] || echo >>"$SERVER_CONFIG"
	cat >>"$SERVER_CONFIG" <<EOF

# setup-hop-server.sh: outbound connections only through cc-client, see $HOP_ROUTING
egress:
  ipv4: "$HOP_SRC"
EOF
fi
install -m 0755 "$SCRIPT_DIR/hop-routing.sh" "$HOP_ROUTING"
# the drop-in below needs the resolved stub
ensure_resolved
mkdir -p "$SERVER_DROPIN_DIR"
cat >"$SERVER_DROPIN_DIR/hop.conf" <<EOF
# setup-hop-server.sh: cc-server connects from $HOP_SRC, routed only into the cc-client tunnel
[Unit]
Wants=systemd-resolved.service
After=systemd-resolved.service

[Service]
ExecStartPre=$HOP_ROUTING up
# cc-server resolves through systemd-resolved, it sends all names to cc-client's DNS on its tun:
# instant local answers and the upstream server resolves the real names. With the host's
# resolv.conf every lookup goes through the tunnel, and its nameservers may be unreachable
# there (e.g. a provider DNS inside cc-client's 198.18.0.0/15), each such one costs a timeout.
BindReadOnlyPaths=$RESOLVED_STUB:/etc/resolv.conf
EOF
systemctl daemon-reload
systemctl restart covert-connect
systemctl is-active --quiet covert-connect || die "covert-connect failed to start, see: journalctl -u covert-connect"

CC_SERVER_URI=$SERVER_URI CC_CLIENT_STATE=all CC_REPLY_ROUTING=1 bash "$SCRIPT_DIR/setup-client.sh"

info "Checking cc-server outbound IP"
HOP_IP=$(public_ip --interface "$HOP_SRC")
echo "Direct IP: ${DIRECT_IP:-unknown}"
echo "Via hop:   ${HOP_IP:-unknown}"
if [[ -z $HOP_IP ]]; then
	warn "Could not reach the internet through the upstream server, see: journalctl -u $CLIENT_UNIT and /tmp/cc-client.log"
elif [[ $HOP_IP == "$DIRECT_IP" ]]; then
	warn "Outbound IP didn't change, traffic doesn't go through the upstream server."
else
	ok "cc-server traffic goes through the upstream server."
fi

info "Checking that nothing goes direct (cc-client stopped for a moment)"
systemctl stop "$CLIENT_UNIT"
LEAK_IP=$(public_ip --interface "$HOP_SRC")
systemctl start "$CLIENT_UNIT"
if [[ -n $LEAK_IP ]]; then
	warn "With cc-client stopped cc-server reached the internet as $LEAK_IP, check: ip rule; ip route show table 25444"
else
	ok "With cc-client stopped cc-server can't reach the internet."
fi
wait_client_api

echo
echo "To turn the hop off:"
echo "  remove 'egress' from $SERVER_CONFIG"
echo "  rm $SERVER_DROPIN_DIR/hop.conf && $HOP_ROUTING down"
echo "  systemctl daemon-reload && systemctl restart covert-connect"
echo "  systemctl disable --now $CLIENT_UNIT  # optional"
