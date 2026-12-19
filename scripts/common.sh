# shellcheck shell=bash
# Shared helpers for the setup-*.sh scripts. Source it, don't run it.

REPO_DIR=$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." && pwd )

info() { echo -e "\n\033[36m==> $*\033[0m"; }
ok() { echo -e "\033[32m$*\033[0m"; }
warn() { echo -e "\033[33m$*\033[0m" >&2; }
die() {
	echo -e "\033[31m$*\033[0m" >&2
	exit 1
}

require_root() {
	[[ $EUID -eq 0 ]] || die "Please run as root (use sudo)"
}

# ask VAR "prompt" [default]
ask() {
	local __var=$1 __prompt=$2 __default=${3-} __reply
	[[ -n $__default ]] && __prompt+=" [$__default]"
	read -rp "$__prompt: " __reply || true
	printf -v "$__var" '%s' "${__reply:-$__default}"
}

# confirm "prompt" [y|n]
confirm() {
	local default=${2:-y} hint="[Y/n]" reply
	[[ $default == y ]] || hint="[y/N]"
	read -rp "$1 $hint: " reply || true
	[[ ${reply:-$default} =~ ^[Yy] ]]
}

pkg_install() {
	if command -v apt-get >/dev/null 2>&1; then
		DEBIAN_FRONTEND=noninteractive apt-get update
		DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
	elif command -v dnf >/dev/null 2>&1; then
		dnf install -y "$@"
	elif command -v yum >/dev/null 2>&1; then
		yum install -y "$@"
	elif command -v pacman >/dev/null 2>&1; then
		pacman -Sy --noconfirm "$@"
	elif command -v zypper >/dev/null 2>&1; then
		zypper --non-interactive install "$@"
	else
		die "No supported package manager found. Install manually: $*"
	fi
}

ensure_build_tools() {
	if command -v cc >/dev/null 2>&1 && command -v make >/dev/null 2>&1 &&
		command -v pkg-config >/dev/null 2>&1 && command -v curl >/dev/null 2>&1; then
		return 0
	fi

	echo "Installing build tools..."
	if command -v apt-get >/dev/null 2>&1; then
		pkg_install build-essential pkg-config curl ca-certificates
	elif command -v pacman >/dev/null 2>&1; then
		pkg_install base-devel curl
	else
		pkg_install gcc gcc-c++ make pkgconf curl
	fi
}

# cc-client sets the tun DNS with resolvectl
ensure_resolved() {
	if ! command -v resolvectl >/dev/null 2>&1; then
		echo "systemd-resolved is required by cc-client, installing..."
		pkg_install systemd-resolved
	fi
	systemctl enable --now systemd-resolved
}

ensure_cargo() {
	if ! command -v cargo >/dev/null 2>&1 && [[ -x "$HOME/.cargo/bin/cargo" ]]; then
		export PATH="$HOME/.cargo/bin:$PATH"
	fi
	if command -v cargo >/dev/null 2>&1; then
		return 0
	fi

	confirm "Rust toolchain not found. Install it with rustup?" y || die "cargo is required to build covert-connect."
	curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
	export PATH="$HOME/.cargo/bin:$PATH"
}

# The protocol uses time based keys, so the clock must be correct.
enable_ntp() {
	if command -v timedatectl >/dev/null 2>&1; then
		timedatectl set-ntp true 2>/dev/null || warn "Could not enable NTP time sync, make sure the clock is correct."
	fi
}

# The release-prod profile (fat LTO, 1 codegen unit) peaks at ~1.1 GB when linking cc-client,
# so small VPSes (1 GB) get a temporary swap file for the build. 2 GB VPSes report ~1.9 GB.
BUILD_MIN_MEM_MB=1800
BUILD_SWAP=/var/tmp/cc-build.swap
BUILD_SWAP_MB=1536
# free disk space left for the build output after the swap file
BUILD_DISK_RESERVE_MB=1024

# RAM + swap in MiB
mem_total_mb() {
	awk '/^(MemTotal|SwapTotal):/ { kb += $2 } END { print int(kb / 1024) }' /proc/meminfo
}

add_build_swap() {
	local dir free_mb
	dir=$(dirname "$BUILD_SWAP")
	free_mb=$(df -Pm "$dir" | awk 'NR == 2 { print $4 }')
	if ((free_mb < BUILD_SWAP_MB + BUILD_DISK_RESERVE_MB)); then
		warn "Not enough disk space for a swap file: $free_mb MB free in $dir, need $((BUILD_SWAP_MB + BUILD_DISK_RESERVE_MB)) MB."
		return 1
	fi

	rm -f "$BUILD_SWAP"
	# dd instead of fallocate: swapon rejects fallocated files on some filesystems
	if ! dd if=/dev/zero of="$BUILD_SWAP" bs=1M count="$BUILD_SWAP_MB" status=none ||
		! chmod 600 "$BUILD_SWAP" || ! mkswap "$BUILD_SWAP" >/dev/null; then
		warn "Could not create swap file $BUILD_SWAP."
		rm -f "$BUILD_SWAP"
		return 1
	fi
	if ! swapon "$BUILD_SWAP"; then
		warn "swapon $BUILD_SWAP failed (container VPSes like OpenVZ/LXC don't allow swap: $(systemd-detect-virt 2>/dev/null || echo unknown virtualization))."
		rm -f "$BUILD_SWAP"
		return 1
	fi
}

remove_build_swap() {
	swapoff "$BUILD_SWAP" 2>/dev/null || true
	rm -f "$BUILD_SWAP"
}

# build_and_install <crate>, the crate and the binary have the same name
build_and_install() {
	(
		cd "$REPO_DIR" || exit
		if (($(mem_total_mb) < BUILD_MIN_MEM_MB)); then
			export CARGO_BUILD_JOBS=1
			if add_build_swap; then
				trap remove_build_swap EXIT
				warn "Low memory: building with 1 job and a temporary ${BUILD_SWAP_MB} MB swap file ($BUILD_SWAP)."
			else
				# containers (LXC/OpenVZ) usually can't swapon, trade some speed for memory
				export CARGO_PROFILE_RELEASE_PROD_LTO=false CARGO_PROFILE_RELEASE_PROD_CODEGEN_UNITS=16
				warn "Low memory and no swap file possible: building with 1 job and without LTO."
			fi
		fi
		cargo build -p "$1" --profile release-prod
	)
	install -m 0755 "$REPO_DIR/target/release-prod/$1" "/usr/local/bin/$1"
}

# public_ip [curl args...], e.g. public_ip --interface 10.0.0.1
# shellcheck disable=SC2120
public_ip() {
	curl -4 -s --max-time 5 "$@" https://api.ipify.org 2>/dev/null ||
		curl -4 -s --max-time 5 "$@" https://ifconfig.me 2>/dev/null ||
		curl -4 -s --max-time 5 "$@" https://icanhazip.com 2>/dev/null ||
		true
}

# ask_server_uri "prompt": sets SERVER_URI to a cc:// URI
ask_server_uri() {
	local input key
	echo "Enter a cc:// URI, or a host: 'domain' (HTTPS via nginx), 'domain:port' or 'ip:port' (direct)."
	ask input "$1"
	[[ -n $input ]] || die "Server is required."

	if [[ $input == cc://* ]]; then
		# shellcheck disable=SC2034 # used by the caller
		SERVER_URI=$input
	else
		[[ $input != *://* ]] || die "Use a cc:// URI or a plain host, got: $input"
		ask key "Server key"
		[[ $key =~ ^[A-Za-z0-9_-]+$ ]] || die "Invalid key, expected base64url (as printed by cc-server -n)."
		# shellcheck disable=SC2034
		SERVER_URI="cc://$input?k=$key"
	fi
}

wait_client_api() {
	for _ in $(seq 1 30); do
		cc-client list >/dev/null 2>&1 && return 0
		sleep 1
	done
	die "cc-client API is not responding, see: journalctl -u covert-connect-client"
}
