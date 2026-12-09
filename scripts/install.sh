#!/usr/bin/env bash
# Downloads covert-connect from GitHub and runs one of the setup scripts:
#   curl -fsSL https://raw.githubusercontent.com/wicked-code/covert-connect/master/scripts/install.sh | sudo bash -s -- server
#   curl -fsSL https://raw.githubusercontent.com/wicked-code/covert-connect/master/scripts/install.sh | sudo bash -s -- hop --branch dev
# Re-run it to update: the existing checkout is switched to the latest commit of the branch.
set -euo pipefail

REPO_URL=https://github.com/wicked-code/covert-connect.git
BRANCH=master
DIR=/opt/covert-connect

usage() {
	cat <<EOF
Usage: install.sh server|hop|client [--branch BRANCH] [--dir DIR] [--repo URL]

  server    a server (setup-server.sh)
  hop       a hop server: client -> this server -> upstream server -> target (setup-hop-server.sh)
  client    cc-client as a service (setup-client.sh)

  --branch  git branch to install, default: $BRANCH
  --dir     where to put the source code, default: $DIR
  --repo    git repository, default: $REPO_URL
EOF
}

die() {
	echo -e "\033[31m$*\033[0m" >&2
	exit 1
}

install_git() {
	command -v git >/dev/null 2>&1 && return 0
	echo "Installing git..."
	if command -v apt-get >/dev/null 2>&1; then
		DEBIAN_FRONTEND=noninteractive apt-get update
		DEBIAN_FRONTEND=noninteractive apt-get install -y git ca-certificates
	elif command -v dnf >/dev/null 2>&1; then
		dnf install -y git
	elif command -v yum >/dev/null 2>&1; then
		yum install -y git
	elif command -v pacman >/dev/null 2>&1; then
		pacman -Sy --noconfirm git
	elif command -v zypper >/dev/null 2>&1; then
		zypper --non-interactive install git
	else
		die "No supported package manager found, install git manually."
	fi
}

# The whole script is read before main runs, so commands reading stdin (piped script) can't eat it.
main() {
	local type="" script
	while (( $# )); do
		case $1 in
			server | hop | client) type=$1 ;;
			--branch) BRANCH=${2:?--branch needs a value}; shift ;;
			--dir) DIR=${2:?--dir needs a value}; shift ;;
			--repo) REPO_URL=${2:?--repo needs a value}; shift ;;
			-h | --help) usage; exit 0 ;;
			*) usage >&2; die "Unknown argument: $1" ;;
		esac
		shift
	done
	[[ -n $type ]] || { usage >&2; exit 2; }
	case $type in
		server) script=setup-server.sh ;;
		hop) script=setup-hop-server.sh ;;
		client) script=setup-client.sh ;;
	esac

	[[ $EUID -eq 0 ]] || die "Please run as root (use sudo)"
	install_git

	if [[ -d $DIR/.git ]]; then
		echo "Updating $DIR to $BRANCH"
		[[ -z $(git -C "$DIR" status --porcelain --untracked-files=no) ]] ||
			die "$DIR has local changes, commit or revert them (git -C $DIR status)."
		git -C "$DIR" fetch --depth 1 "$REPO_URL" "$BRANCH"
		git -C "$DIR" checkout -q -B "$BRANCH" FETCH_HEAD
	elif [[ -e $DIR && -n $(ls -A "$DIR") ]]; then
		die "$DIR exists and isn't a git checkout, remove it or use --dir."
	else
		echo "Downloading $REPO_URL ($BRANCH) to $DIR"
		git clone --depth 1 --branch "$BRANCH" "$REPO_URL" "$DIR"
	fi
	echo "Version: $(git -C "$DIR" log -1 --format='%h %s')"

	[[ -f $DIR/scripts/$script ]] || die "$script not found in branch $BRANCH."
	# with "curl | bash" stdin is the script, the setup questions must read the terminal
	if { : </dev/tty; } 2>/dev/null; then
		exec bash "$DIR/scripts/$script" </dev/tty
	fi
	exec bash "$DIR/scripts/$script"
}

main "$@"
