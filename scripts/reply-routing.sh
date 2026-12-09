#!/usr/bin/env bash
# Usage: reply-routing.sh up|down (installed as /usr/local/sbin/cc-reply-routing)
#
# Keeps replies to inbound connections (ssh, nginx, cc-server) out of the cc-client tun.
# On Linux cc-client routes 0.0.0.0/1 + 128.0.0.0/1 (::/1 + 8000::/1) into its tun, these
# routes are more specific than the default one, so replies follow them too and connections hang.
# Packets with a source address of the default interface keep the original routes, that's
# replies to inbound connections and cc-client's own sockets (bound to that interface):
#   from <addr> lookup main suppress_prefixlength 1   main without default and split routes,
#                                                     LAN, docker, other VPN routes still apply
#   from <addr> lookup 25443                          copy of the original default route
# New outbound connections get the tun address as source and still go through the tun.
# Run it before cc-client starts (ExecStartPre), while the default route is the original one.
set -euo pipefail

TUN=cc_tun
TABLE=25443
PRIO_MAIN=32000
PRIO_DEFAULT=32001
WAIT_SECONDS=30

down() {
	local family prio
	for family in -4 -6; do
		for prio in "$PRIO_MAIN" "$PRIO_DEFAULT"; do
			# one rule per address
			while ip "$family" rule del priority "$prio" 2>/dev/null; do :; done
		done
		ip "$family" route flush table "$TABLE" 2>/dev/null || true
	done
}

# default_route -4|-6: prints "via dev onlink" of the first default route not via the tun,
# via is "-" for a device route
default_route() {
	ip "$1" route show default 2>/dev/null | awk -v tun="$TUN" '
		$1 == "default" {
			via = "-"; dev = ""; onlink = 0
			for (i = 2; i <= NF; i++) {
				if ($i == "via") via = $(i + 1)
				else if ($i == "dev") dev = $(i + 1)
				else if ($i == "onlink") onlink = 1
			}
			if (dev != "" && dev != tun) { print via, dev, onlink; exit }
		}'
}

# up_family -4|-6, the family must have a default route
up_family() {
	local family=$1 via dev onlink addr
	read -r via dev onlink <<<"$(default_route "$family")"

	local route=(default dev "$dev")
	if [[ $via != - ]]; then
		route=(default via "$via" dev "$dev")
	fi
	if (( onlink )); then
		route+=(onlink)
	fi
	ip "$family" route replace "${route[@]}" table "$TABLE"

	# scope global: no loopback and link-local addresses
	for addr in $(ip -o "$family" addr show dev "$dev" scope global | awk '{ sub("/.*", "", $4); print $4 }'); do
		ip "$family" rule add from "$addr" lookup main suppress_prefixlength 1 priority "$PRIO_MAIN"
		ip "$family" rule add from "$addr" lookup "$TABLE" priority "$PRIO_DEFAULT"
		echo "replies from $addr bypass $TUN"
	done
}

up() {
	local i family any=0
	# at boot the network may not be configured yet
	for (( i = 0; i < WAIT_SECONDS; i++ )); do
		[[ -z $(default_route -4) && -z $(default_route -6) ]] || break
		sleep 1
	done

	down
	for family in -4 -6; do
		[[ -n $(default_route "$family") ]] || continue
		up_family "$family"
		any=1
	done
	(( any )) || { echo "no default route found" >&2; exit 1; }
}

case ${1-} in
	up) up ;;
	down) down ;;
	*)
		echo "Usage: $0 up|down" >&2
		exit 2
		;;
esac
