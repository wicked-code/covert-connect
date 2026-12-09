#!/usr/bin/env bash
# One-shot setup of a new covert-connect server (VPS):
# build tools + Rust, cc-server with config and a new key, systemd service,
# network tweaks, optional nginx + HTTPS. Prints the URI for the client at the end.
# Safe to re-run: an existing config (and its key) is kept unless you say otherwise.
set -euo pipefail

SCRIPT_DIR=$( cd "$( dirname "$0" )" && pwd )
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

require_root

SERVER_CONFIG=/etc/covert-connect/server.yaml

# Ask everything first, so the rest can run unattended.
KEEP_CONFIG=0
if [[ -f $SERVER_CONFIG ]] && confirm "Keep existing $SERVER_CONFIG (and its key)?" y; then
	KEEP_CONFIG=1
fi
ask DOMAIN "Domain name for nginx + HTTPS, must point to this host (leave blank to skip nginx)"

info "Installing prerequisites"
ensure_build_tools
ensure_cargo
enable_ntp

# the binary can't be replaced while it's running
systemctl stop covert-connect 2>/dev/null || true

if (( KEEP_CONFIG )); then
	info "Building cc-server (keeping existing config)"
	build_and_install cc-server
else
	info "Installing default config with a new key"
	bash "$SCRIPT_DIR/install-default-config.sh"
fi

info "Installing covert-connect service"
bash "$SCRIPT_DIR/install-service.sh"
systemctl restart covert-connect
systemctl is-active --quiet covert-connect || die "covert-connect failed to start, see: journalctl -u covert-connect"

info "Tuning network (BBR)"
bash "$SCRIPT_DIR/tweak-net.sh" || warn "tweak-net.sh failed, continuing."

NGINX_OK=0
if [[ -n $DOMAIN ]]; then
	info "Setting up nginx + HTTPS for $DOMAIN"
	if CC_DOMAIN=$DOMAIN bash "$SCRIPT_DIR/setup-nginx.sh"; then
		NGINX_OK=1
	else
		warn "setup-nginx.sh failed, clients can still connect directly."
	fi
fi

info "Tuning network for high load"
bash "$SCRIPT_DIR/tweak-net-load.sh" || warn "tweak-net-load.sh failed, continuing."

KEY=$(sed -nE 's/^key:[[:space:]]*"?([^"[:space:]]*)"?.*/\1/p' "$SERVER_CONFIG" | head -n 1)
PORT=$(sed -nE 's/^address:.*:([0-9]+)"?[[:space:]]*$/\1/p' "$SERVER_CONFIG" | head -n 1)

if (( NGINX_OK )); then
	CLIENT_URI="cc://$DOMAIN?k=$KEY"
else
	CLIENT_URI="cc://$(public_ip):$PORT?k=$KEY"
fi

if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
	warn "ufw is active: make sure ports 80/443 (nginx) or $PORT (direct) are allowed."
fi

info "Server is ready"
echo "Add it on the client with:"
ok "  cc-client add \"$CLIENT_URI\""
