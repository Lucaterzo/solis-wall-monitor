#!/usr/bin/env bash
# Open <URL> on the TV box in Chromium kiosk mode via SSH.
# From the repo root, use: ./open-page.sh … (this file is in lib/kiosk/).
#
#   ./open-page.sh "https://glances.lucacapuozzo.it"    # only now (does not change boot)
#   ./open-page.sh -boot glances.lucacapuozzo.it        # at next X start opens this (writes .xinitrc)
#   ./open-page.sh glances.lucacapuozzo.it -boot        # same
#   BOX=myhost ./open-page.sh "https://..."
#   KIOSK_HOME=/home/other ./open-page.sh …             # startx session home (default: /home/admin)
#   KIOSK_USER=other ./open-page.sh …                   # optional if home owner is unclear (rare)
#
# Roles:
# - **Kiosk session** = the user running startx (usually **admin**). This script always passes
#   KIOSK_HOME=/home/admin so files (.tvbox-kiosk-url, pkill target) stay consistent even if SSH `box` is admin.
# - **root@box**: only for install/maintenance (scripts in /usr/local/bin, global pkill).
#   Do not run `pkill -f …` as admin from an SSH shell: the command line can contain the same string
#   and close the SSH session.
#
# zsh expands ? * [ ] in arguments: quote the URL, or:
#   noglob ./open-page.sh https://unsplash.it/1920/1080?random
#   TVBOX_PAGE_URL='https://unsplash.it/1920/1080?random' ./open-page.sh
#
# On the box (one-time), copy scripts, e.g.:
#   scp lib/kiosk/box-kiosk-page.sh lib/kiosk/tvbox-kiosk-loop.sh root@box:~/ \\
#     && ssh root@box 'install -m755 ~/box-kiosk-page.sh ~/tvbox-kiosk-loop.sh /usr/local/bin/'
# Optional: BOX_KIOSK_SCRIPT=/other/path (on the box)
#
# Via VPS (relay): place tvbox-relay.sh on the VPS, then:
#   TVBOX_VPS=your_vps ./open-page.sh "https://..."
# Optional: TVBOX_VPS_RELAY_PATH=/home/user/tvbox-relay.sh
#
# Requires: SSH to the TV host (default BOX=box) or (with TVBOX_VPS) to the VPS;
# on the TV: X :0, box-kiosk-page.sh (KIOSK_HOME = the startx session home)
#
set -euo pipefail

BOX="${BOX:-box}"
BOOT=0
URL=""
MODE=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --login) MODE="login"; shift ;;
    --monitor) MODE="monitor"; shift ;;
    -boot|--boot) BOOT=1; shift ;;
    --save) BOOT=1; shift ;;  # alias di -boot
    -h|--help)
      echo "Usage: $0 [ --login | --monitor ] [ -boot ] <URL|host>"
      echo ""
      echo "  (default)   open the page now (does not change what happens at boot)"
      echo "  -boot       persist across reboot (writes kiosk user .xinitrc; see KIOSK_HOME in box-kiosk-page.sh)"
      echo "  --login     set kiosk mode to 'login' (disables automation helpers)"
      echo "  --monitor   set kiosk mode to 'monitor' (helpers run only on configured Solis URLs)"
      echo ""
      echo "  BOX=host   SSH to the TV (default: box)"
      echo "  KIOSK_HOME=…  startx session home (default: /home/admin)"
      echo "  KIOSK_USER=…  kiosk user (optional; usually derived from KIOSK_HOME owner)"
      echo "  BOX_KIOSK_SCRIPT=path  script on the *box* (default: /usr/local/bin/box-kiosk-page.sh)"
      echo "  TVBOX_VPS=ssh_alias   relay via a VPS (requires tvbox-relay.sh on the VPS)"
      echo "  TVBOX_VPS_RELAY_PATH=...   (on VPS) path to tvbox-relay.sh (default: \\\$HOME/bin/...)"
      echo "  zsh: URL with ? * [ ] → quote it, or use: noglob ./open-page.sh … or TVBOX_PAGE_URL='…' ./open-page.sh"
      exit 0
      ;;
    -*)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
    *)
      if [ -n "${URL:-}" ]; then
        echo "Too many arguments (only one URL/host)." >&2
        exit 1
      fi
      URL="$1"
      shift
      ;;
  esac
done

if [ -z "${URL:-}" ] && [ -n "${TVBOX_PAGE_URL:-}" ]; then
  URL="$TVBOX_PAGE_URL"
fi

if [ -z "${URL:-}" ]; then
  echo "Usage: $0 [ --login | --monitor ] [ -boot ] <URL|host>" >&2
  echo "  (zsh URL with ?: quote it, use noglob, or TVBOX_PAGE_URL='…' $0)" >&2
  exit 1
fi
case "$URL" in
  http://*|https://*) ;;
  *) URL="https://${URL}" ;;
esac
case "$URL" in
  http://*|https://*) ;;
  *)
    echo "Invalid URL: $URL" >&2
    exit 1
    ;;
esac

# Relay via a VPS running tvbox-relay.sh (same effect, SSH from VPS -> TV)
if [ -n "${TVBOX_VPS:-}" ]; then
  if [ -n "${MODE:-}" ]; then
    echo "Error: --login/--monitor is not supported via TVBOX_VPS relay yet." >&2
    exit 2
  fi
  VREL="${TVBOX_VPS_RELAY_PATH-}"
  KIOSK_H="${KIOSK_HOME:-/home/admin}"
  KIOSK_U="${KIOSK_USER:-}"
  exec ssh -o BatchMode=yes -o ConnectTimeout=20 "$TVBOX_VPS" \
    bash -s -- "$BOOT" "$URL" "$BOX" "$VREL" "$KIOSK_H" "$KIOSK_U" <<'VPSH'
set -euo pipefail
BOOT_B="$1"
U="$2"
TVBOX_SSH="$3"
R="${4:-$HOME/bin/tvbox-relay.sh}"
KH="${5:-/home/admin}"
KU="${6:-}"
[ -f "$R" ] || R="$HOME/tvbox-relay.sh"
[ -f "$R" ] || { echo "Missing tvbox-relay.sh on the VPS (4th arg or \"\$HOME/bin/tvbox-relay.sh\")" >&2; exit 1; }
chmod +x "$R" 2>/dev/null || true
REL_ENV=(TVBOX_SSH="$TVBOX_SSH" KIOSK_HOME="$KH")
[ -n "$KU" ] && REL_ENV+=(KIOSK_USER="$KU")
if [ "$BOOT_B" = "1" ]; then
  exec env "${REL_ENV[@]}" "$R" -boot "$U"
else
  exec env "${REL_ENV[@]}" "$R" "$U"
fi
VPSH
fi

RK="${BOX_KIOSK_SCRIPT:-/usr/local/bin/box-kiosk-page.sh}"
KIOSK_H="${KIOSK_HOME:-/home/admin}"
BOX_ENV=(env "KIOSK_HOME=$KIOSK_H")
if [ -n "${KIOSK_USER:-}" ]; then
  BOX_ENV+=("KIOSK_USER=$KIOSK_USER")
fi

if [ -n "${MODE:-}" ]; then
  # Write mode file in the kiosk session home so tvbox-kiosk-loop can toggle helpers at runtime.
  # We do this before triggering the URL change so that the next Chromium restart happens in the right mode.
  ssh -o BatchMode=yes -o ConnectTimeout=20 "$BOX" env "KIOSK_HOME=$KIOSK_H" sh -lc "printf '%s\n' '$MODE' >\"\$KIOSK_HOME/.tvbox-kiosk-mode\"" >/dev/null
fi

if [ "$BOOT" = 1 ]; then
  exec ssh -o BatchMode=yes -o ConnectTimeout=20 "$BOX" "${BOX_ENV[@]}" bash "$RK" -boot "$URL"
else
  exec ssh -o BatchMode=yes -o ConnectTimeout=20 "$BOX" "${BOX_ENV[@]}" bash "$RK" "$URL"
fi
