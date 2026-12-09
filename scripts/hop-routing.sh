#!/usr/bin/env bash
# Usage: hop-routing.sh up|down|src (installed as /usr/local/sbin/cc-hop-routing)
#
# Hop server: cc-server opens all outbound connections from HOP_SRC ("egress" in server.yaml),
# packets from HOP_SRC go only into the cc-client tun:
#   from HOP_SRC lookup main suppress_prefixlength 0   main without the default route, i.e.
#                                                      cc-client split routes 0.0.0.0/1 + 128.0.0.0/1
#   from HOP_SRC lookup 25444                          unreachable default
# If cc-client is down its tun and split routes are gone and connections fail instead of going direct.
# HOP_SRC isn't routable outside of this host, so a packet sent via a more specific route
# (e.g. a directly connected subnet) gets no reply.
# IPv6: server.yaml has no IPv6 egress address, so cc-server drops IPv6 targets itself.
set -euo pipefail

HOP_SRC=10.255.255.1
TABLE=25444
PRIO_TUN=100
PRIO_BLOCK=101

down() {
	local prio
	# address first: without it cc-server can't bind and nothing is sent
	ip -4 addr del "$HOP_SRC/32" dev lo 2>/dev/null || true
	for prio in "$PRIO_TUN" "$PRIO_BLOCK"; do
		while ip -4 rule del priority "$prio" 2>/dev/null; do :; done
	done
	ip -4 route flush table "$TABLE" 2>/dev/null || true
}

up() {
	down
	# routing first, the address last
	ip -4 route add unreachable default table "$TABLE"
	ip -4 rule add from "$HOP_SRC" lookup main suppress_prefixlength 0 priority "$PRIO_TUN"
	ip -4 rule add from "$HOP_SRC" lookup "$TABLE" priority "$PRIO_BLOCK"
	ip -4 addr add "$HOP_SRC/32" dev lo
}

case ${1-} in
	up) up ;;
	down) down ;;
	src) echo "$HOP_SRC" ;;
	*)
		echo "Usage: $0 up|down|src" >&2
		exit 2
		;;
esac
