#!/bin/sh
# Preferred resolution: 1360x768 (native EDID on this TV/box)
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

TVBOX_SOLIS_ENV_FILE="${TVBOX_SOLIS_ENV_FILE:-$HOME/.tvbox-solis-monitor.env}"
if [ -r "$TVBOX_SOLIS_ENV_FILE" ]; then
  # shellcheck disable=SC1090
  . "$TVBOX_SOLIS_ENV_FILE"
fi

xset s off
xset -dpms
xset s noblank

command -v xsetroot >/dev/null 2>&1 && xsetroot -solid '#1a1a2e' 2>/dev/null || true

xrandr --output Composite-1 --off 2>/dev/null || true
sleep 1.2

OUT=""
i=0
while [ "$i" -lt 12 ]; do
  OUT=$(xrandr 2>/dev/null | awk '/^HDMI-.* connected/ { gsub(/primary/,""); print $1; exit }')
  [ -n "$OUT" ] && break
  sleep 0.35
  i=$((i + 1))
done
[ -z "$OUT" ] && OUT=$(xrandr 2>/dev/null | awk '/ connected/ { gsub(/primary/,""); print $1; exit }')
[ -z "$OUT" ] && OUT=HDMI-1

if [ -n "$OUT" ]; then
  mode_set=0
  for mode in ${TVBOX_DISPLAY_MODES:-1024x600 1360x768 1280x720 1920x1080}; do
    if xrandr --output "$OUT" --mode "$mode" --pos 0x0 --primary 2>/dev/null; then
      mode_set=1
      break
    fi
  done
  [ "$mode_set" = 1 ] || xrandr --output "$OUT" --auto --primary --pos 0x0
  xrandr --output "$OUT" --primary 2>/dev/null || true
fi
xrandr --output Composite-1 --off 2>/dev/null || true

# Keep the window aligned to current resolution (avoid odd borders vs root)

# TVBOX_KIOSK_LOOP — runtime URL in /home/admin/.tvbox-kiosk-url (updated by box-kiosk-page.sh)
# Kiosk automation mode:
# - monitor: enable domstrip + auto-scroll (default)
# - login:   disable helpers so interactive login works
: "${TVBOX_KIOSK_MODE_FILE:=$HOME/.tvbox-kiosk-mode}"
: "${TVBOX_AUTOMATION_URL_PREFIX:=https://www.soliscloud.com/}"
: "${TVBOX_DOMSTRIP_ENABLE:=1}"
: "${TVBOX_DOMSTRIP_START_DELAY_SEC:=0}"
: "${TVBOX_DOMSTRIP_INTERVAL_SEC:=2}"
: "${TVBOX_DOMSTRIP_URL_PREFIX:=https://www.soliscloud.com/}"
: "${TVBOX_DOMSTRIP_SHADOW_HOST_SELECTOR:=#app > section > section > main > div > div.el-scrollbar__wrap.el-scrollbar__wrap--hidden-default > div > div > div:nth-child(1) > wujie-app}"
: "${TVBOX_DOMSTRIP_SELECTORS:=#app > div > div.header,#general-situation > div > div.left-menu.nav,#app > div > div.sidebar,#app > div > div.sidebar > div > ul,#general-situation > div > div.main > div.station-content > div.left-box > div.energy-storage-animation.gl-content2 > div.flow-diagram-box > div.tab-switch-right}"
: "${TVBOX_DOMSTRIP_HIDE_FIXED:=1}"
: "${TVBOX_SCROLL_ENABLE:=1}"
: "${TVBOX_SCROLL_DELAY_SEC:=15}"
: "${TVBOX_SCROLL_AGGRESSIVE:=1}"
: "${TVBOX_SCROLL_INTERVAL_SEC:=10}"
: "${TVBOX_SCROLL_RESET:=1}"
: "${TVBOX_SCROLL_TARGET_SELECTOR_X:=.el-scrollbar__wrap.el-scrollbar__wrap--hidden-default}"
: "${TVBOX_SCROLL_TARGET_SELECTOR_Y:=html, body}"
: "${TVBOX_SCROLL_TARGET_SHADOW_HOST_SELECTOR_Y:=$TVBOX_DOMSTRIP_SHADOW_HOST_SELECTOR}"
: "${TVBOX_WINDOW_SIZE:=1024,600}"
: "${TVBOX_ZOOM_FACTOR:=1.25}"
: "${TVBOX_SCROLL_DX:=245}"
: "${TVBOX_SCROLL_DY:=116}"
export TVBOX_KIOSK_MODE_FILE TVBOX_AUTOMATION_URL_PREFIX TVBOX_DOMSTRIP_ENABLE TVBOX_DOMSTRIP_START_DELAY_SEC
export TVBOX_DOMSTRIP_INTERVAL_SEC TVBOX_DOMSTRIP_URL_PREFIX TVBOX_DOMSTRIP_SHADOW_HOST_SELECTOR
export TVBOX_DOMSTRIP_SELECTORS TVBOX_DOMSTRIP_HIDE_FIXED TVBOX_SCROLL_ENABLE TVBOX_SCROLL_DELAY_SEC
export TVBOX_SCROLL_AGGRESSIVE TVBOX_SCROLL_INTERVAL_SEC TVBOX_SCROLL_RESET TVBOX_SCROLL_TARGET_SELECTOR_X
export TVBOX_SCROLL_TARGET_SELECTOR_Y TVBOX_SCROLL_TARGET_SHADOW_HOST_SELECTOR_Y TVBOX_WINDOW_SIZE
export TVBOX_ZOOM_FACTOR TVBOX_SCROLL_DX TVBOX_SCROLL_DY
exec /usr/local/bin/tvbox-kiosk-loop.sh
