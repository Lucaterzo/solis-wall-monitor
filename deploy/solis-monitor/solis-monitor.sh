#!/usr/bin/env bash
# Restore (or sync from remote) the known-good \"Solis monitor\" setup:
# kiosk scripts in /usr/local/bin, plus .xinitrc and URL in the admin home.
#
# Usage (from your Mac, in this repo):
#   ./solis-monitor.sh restore              # install scripts + snapshots to the box
#   ./solis-monitor.sh restore --restart-x  # same + restart X session (applies .xinitrc exports)
#   ./solis-monitor.sh pull                 # pull from box → deploy/solis-monitor/admin.* (after manual tuning)
#   BOX=tvbox.local ./solis-monitor.sh restore
#
# Useful variables:
#   BOX=box              SSH host alias (as in ~/.ssh/config)
#   ROOT_SSH=root@box    Override for root SSH (install to /usr/local/bin)
#   KIOSK_USER=admin     startx session user
#   KIOSK_HOME=/home/admin
#   PULL_SSH=box         (pull only) SSH host with read access to KIOSK_HOME
#   SOLIS_MONITOR_ENV=path  local env to install (default: config/solis-monitor.local.env if present, else example)
#
set -euo pipefail

SUBCMD="${1:-}"
shift || true

RESTART_X=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --restart-x) RESTART_X=1; shift ;;
    -h|--help) SUBCMD=help; shift ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

BOX="${BOX:-box}"
ROOT_SSH="${ROOT_SSH:-root@${BOX}}"
KIOSK_USER="${KIOSK_USER:-admin}"
KIOSK_HOME="${KIOSK_HOME:-/home/${KIOSK_USER}}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
KIOSK_LIB="${REPO_ROOT}/lib/kiosk"
SNAP_XINIT="${SCRIPT_DIR}/admin.xinitrc"
SNAP_URL="${SCRIPT_DIR}/admin.tvbox-kiosk-url"
DEFAULT_ENV="${REPO_ROOT}/config/solis-monitor.env.example"
LOCAL_ENV="${SOLIS_MONITOR_ENV:-}"
if [ -z "$LOCAL_ENV" ]; then
  if [ -f "${REPO_ROOT}/config/solis-monitor.local.env" ]; then
    LOCAL_ENV="${REPO_ROOT}/config/solis-monitor.local.env"
  else
    LOCAL_ENV="$DEFAULT_ENV"
  fi
fi

die() { echo "$*" >&2; exit 1; }

usage() {
  awk 'NR >= 2 && /^#/ { sub(/^# ?/, ""); print; next } NR >= 2 { exit }' "$0"
}

ensure_local_sources() {
  for f in tvbox-kiosk-loop.sh tvbox-kiosk-domstrip.py box-kiosk-page.sh tvbox-kiosk-state.py; do
    [ -f "${KIOSK_LIB}/${f}" ] || die "Missing ${KIOSK_LIB}/${f}"
  done
  [ -f "$SNAP_XINIT" ] || die "Missing snapshot $SNAP_XINIT"
  [ -f "$SNAP_URL" ] || die "Missing snapshot $SNAP_URL"
  [ -f "$LOCAL_ENV" ] || die "Missing Solis env file $LOCAL_ENV"
}

remote_install_bins() {
  local tmp="/tmp/tvbox-solis-install.$$"
  ssh -o BatchMode=yes "$ROOT_SSH" "mkdir -p '$tmp'" || die "Root SSH to $ROOT_SSH is not available (required to install into /usr/local/bin)."
  scp -q "${KIOSK_LIB}/tvbox-kiosk-loop.sh" \
        "${KIOSK_LIB}/tvbox-kiosk-domstrip.py" \
        "${KIOSK_LIB}/box-kiosk-page.sh" \
        "${KIOSK_LIB}/tvbox-kiosk-state.py" \
        "${ROOT_SSH}:${tmp}/"
  ssh "$ROOT_SSH" "install -m755 '${tmp}/tvbox-kiosk-loop.sh' '${tmp}/tvbox-kiosk-domstrip.py' '${tmp}/box-kiosk-page.sh' '${tmp}/tvbox-kiosk-state.py' /usr/local/bin/ && rm -rf '${tmp}'" \
    || die "Install into /usr/local/bin failed"
  echo "Installed into /usr/local/bin: tvbox-kiosk-loop.sh tvbox-kiosk-domstrip.py box-kiosk-page.sh tvbox-kiosk-state.py"
}

remote_push_admin_files() {
  local tmp="/tmp/tvbox-solis-admin.$$"
  ssh -o BatchMode=yes "$ROOT_SSH" "mkdir -p '$tmp'" || die "Root SSH failed."
  url_file="$SNAP_URL"
  station_url="$(env -i bash -c 'set -a; . "$1" >/dev/null 2>&1; printf "%s" "${TVBOX_SOLIS_STATION_URL:-}"' _ "$LOCAL_ENV")"
  if [ -n "$station_url" ]; then
    url_file="${tmp}.tvbox-kiosk-url"
    printf '%s\n' "$station_url" >"$url_file"
  fi
  scp -q "$SNAP_XINIT" "$url_file" "$LOCAL_ENV" "${ROOT_SSH}:${tmp}/"
  rm -f "${tmp}.tvbox-kiosk-url" 2>/dev/null || true
  ssh "$ROOT_SSH" "install -m755 -o ${KIOSK_USER} -g ${KIOSK_USER} '${tmp}/admin.xinitrc' '${KIOSK_HOME}/.xinitrc' && \
    install -m644 -o ${KIOSK_USER} -g ${KIOSK_USER} '${tmp}/$(basename "$url_file")' '${KIOSK_HOME}/.tvbox-kiosk-url' && \
    install -m600 -o ${KIOSK_USER} -g ${KIOSK_USER} '${tmp}/$(basename "$LOCAL_ENV")' '${KIOSK_HOME}/.tvbox-solis-monitor.env' && \
    rm -rf '${tmp}'" || die "Copying .xinitrc / .tvbox-kiosk-url failed"
  echo "Updated ${KIOSK_HOME}/.xinitrc, .tvbox-kiosk-url, and .tvbox-solis-monitor.env."
  echo "Using local env: $LOCAL_ENV"
}

remote_init_mode_file() {
  # Default to monitor mode after restore.
  ssh "$ROOT_SSH" "install -m644 -o ${KIOSK_USER} -g ${KIOSK_USER} /dev/stdin '${KIOSK_HOME}/.tvbox-kiosk-mode' <<'EOF'\nmonitor\nEOF" \
    || die "Initializing .tvbox-kiosk-mode failed"
  echo "Initialized ${KIOSK_HOME}/.tvbox-kiosk-mode = monitor"
}

maybe_restart_x() {
  if [ "$RESTART_X" != 1 ]; then
    echo "Note: TVBOX_* exports in .xinitrc are only read when the X session starts. Without restarting, the already-running loop may keep old values."
    echo "      Run: $0 restore --restart-x   or restart startx/reboot on the box."
    return 0
  fi
  ssh "$ROOT_SSH" "pkill -u '${KIOSK_USER}' -x Xorg 2>/dev/null || true" || true
  echo "Sent: pkill -u ${KIOSK_USER} -x Xorg (if autologin+startx is configured, the session should restart)."
}

cmd_restore() {
  ensure_local_sources
  remote_install_bins
  remote_push_admin_files
  remote_init_mode_file
  maybe_restart_x
  echo "Restore completed. To change only the page: from repo ./open-page.sh \"https://…\" (see docs/USAGE.md)."
}

cmd_pull() {
  # Host SSH che vede /home/admin (di solito `box` con User admin in ~/.ssh/config).
  local pull_ssh="${PULL_SSH:-${BOX}}"
  ssh "$pull_ssh" "cat '${KIOSK_HOME}/.xinitrc'" >"${SNAP_XINIT}.new" || die "pull .xinitrc fallito (PULL_SSH=..., BOX=..., KIOSK_HOME=...)."
  mv -f "${SNAP_XINIT}.new" "$SNAP_XINIT"
  ssh "$pull_ssh" "cat '${KIOSK_HOME}/.tvbox-kiosk-url'" >"${SNAP_URL}.new" || die "pull URL fallito"
  mv -f "${SNAP_URL}.new" "$SNAP_URL"
  echo "Local snapshots updated: $SNAP_XINIT $SNAP_URL"
}

case "${SUBCMD}" in
  ""|help|-h|--help) usage; exit 0 ;;
  restore) cmd_restore ;;
  pull) cmd_pull ;;
  *) die "Unknown subcommand: ${SUBCMD} (restore | pull | help)" ;;
esac
