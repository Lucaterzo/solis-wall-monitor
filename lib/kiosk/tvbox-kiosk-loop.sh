#!/bin/sh
# Started from .xinitrc (marker TVBOX_KIOSK_LOOP). After each Chromium exit, it re-reads the URL.
# First line of ~/.tvbox-kiosk-url (written by box-kiosk-page.sh); if empty, uses $1 (rare fallback).
# Long URLs (e.g. Solis) stay in that file — in .xinitrc use only `exec …/tvbox-kiosk-loop.sh` without an URL.
#
# Periodic refresh (optional; requires `apt install xdotool` on the box):
#   TVBOX_KIOSK_REFRESH_SEC=300  — every 300s send Ctrl+R to the Chromium window.
#
# Memory / heavy sites (export in .xinitrc before exec to override):
#   TVBOX_RENDERER_PROCESS_LIMIT=12   — allow more renderer processes for complex SPAs
#   TVBOX_RENDERER_PROCESS_LIMIT=0    — no --renderer-process-limit (Chromium default)
#
# Cursor: `apt install unclutter-xfixes`
set -u
DEF="${1:-about:blank}"
HOME="${HOME:-$(getent passwd "$(id -un)" | cut -d: -f6)}"
UFILE="${HOME}/.tvbox-kiosk-url"
MODE_FILE="${TVBOX_KIOSK_MODE_FILE:-${HOME}/.tvbox-kiosk-mode}"
export DISPLAY="${DISPLAY:-:0}"
export XAUTHORITY="${XAUTHORITY:-${HOME}/.Xauthority}"

AUTOMATION_URL_PREFIX="${TVBOX_AUTOMATION_URL_PREFIX:-${TVBOX_DOMSTRIP_URL_PREFIX:-https://www.soliscloud.com/}}"

read_mode() {
  # Modes:
  # - monitor: enable DevTools-based helpers (domstrip + auto-scroll + state restore)
  # - login:   disable helpers so interactive login works reliably
  m="monitor"
  if [ -r "$MODE_FILE" ]; then
    m="$(sed -n '1p' "$MODE_FILE" 2>/dev/null | tr -d '\r' | tr '[:upper:]' '[:lower:]' || true)"
  fi
  case "$m" in
    login) printf '%s' login ;;
    *) printf '%s' monitor ;;
  esac
}

automation_matches_url() {
  # Automation is intentionally site-scoped. It should only run for Solis (or a user-configured prefix),
  # never for arbitrary pages opened with open-page.sh.
  [ -n "${AUTOMATION_URL_PREFIX:-}" ] || return 1
  case "$1" in
    "$AUTOMATION_URL_PREFIX"*) return 0 ;;
    *) return 1 ;;
  esac
}

# Default finestra Chromium (overridable: "1280,720").
# Nota: se la risoluzione X non coincide, forzare window-size può creare bande nere.
WINDOW_SIZE="${TVBOX_WINDOW_SIZE:-1280,720}"

# Log (scrivibile dall'utente kiosk).
LOG="${TVBOX_KIOSK_LOOP_LOG:-${HOME}/.tvbox-kiosk-loop.log}"
mkdir -p "$(dirname "$LOG")" 2>/dev/null || true
exec >>"$LOG" 2>&1

# Aspetta che X sia realmente pronto (evita crash-loop: "Missing X server or $DISPLAY").
wait_for_x() {
  # xdpyinfo è il check più affidabile; fallback: socket X11.
  i=0
  if command -v xdpyinfo >/dev/null 2>&1; then
    while [ "$i" -lt 60 ]; do
      xdpyinfo >/dev/null 2>&1 && return 0
      sleep 0.5
      i=$((i + 1))
    done
    return 1
  fi
  while [ "$i" -lt 60 ]; do
    [ -S "/tmp/.X11-unix/X${DISPLAY#:}" ] && return 0
    sleep 0.5
    i=$((i + 1))
  done
  return 1
}

# Estensione/i Chromium per modifiche DOM/CSS (es. Solis).
# Path separati da ":" (verranno convertiti in lista separata da virgole per Chromium).
EXT_PATHS="${TVBOX_CHROMIUM_EXTENSIONS:-}"
EXT_ARGS=""
if [ -n "${EXT_PATHS}" ]; then
  EXT_LIST="$(printf '%s' "$EXT_PATHS" | tr ':' ',')"
  EXT_ARGS="--disable-extensions-except=${EXT_LIST} --load-extension=${EXT_LIST}"
fi

# Limite renderer: su box a ~2G evita proliferazione di processi (Solis, ecc.). 0 = disabilita.
RPL_VAL="${TVBOX_RENDERER_PROCESS_LIMIT:-10}"
RPL_ARGS=""
case "$RPL_VAL" in
  0) ;;
  *[!0-9]*) ;;
  *) RPL_ARGS="--renderer-process-limit=$RPL_VAL" ;;
esac

# Local DevTools (needed for domstrip + scroll/zoom restore). Bind only to localhost.
DEVTOOLS_PORT="${TVBOX_DEVTOOLS_PORT:-9222}"
DEVTOOLS_ARGS="--remote-debugging-address=127.0.0.1 --remote-debugging-port=${DEVTOOLS_PORT}"

# Scroll persistence (background). Requires: python3 + python3-websockets.
STATE_BIN="${TVBOX_KIOSK_STATE_BIN:-/usr/local/bin/tvbox-kiosk-state.py}"
STATE_FILE="${TVBOX_KIOSK_STATE_FILE:-${HOME}/.tvbox-kiosk-state.json}"
STATE_URL_PREFIX="${TVBOX_KIOSK_URL_PREFIX:-https://www.soliscloud.com/}"
start_state_saveloop() {
  command -v python3 >/dev/null 2>&1 || return 0
  [ -x "$STATE_BIN" ] || return 0
  if pgrep -u "$(id -un)" -f "tvbox-kiosk-state.py save-loop" >/dev/null 2>&1; then
    return 0
  fi
  TVBOX_DEVTOOLS_PORT="$DEVTOOLS_PORT" TVBOX_KIOSK_STATE_FILE="$STATE_FILE" TVBOX_KIOSK_URL_PREFIX="$STATE_URL_PREFIX" \
    nohup python3 "$STATE_BIN" save-loop >/dev/null 2>&1 &
}

stop_state_helpers() {
  pkill -u "$(id -un)" -f "tvbox-kiosk-state.py restore-once" >/dev/null 2>&1 || true
  pkill -u "$(id -un)" -f "tvbox-kiosk-state.py save-loop" >/dev/null 2>&1 || true
}

# DOM strip (CSS via DevTools; avoids fragile extensions). Requires: python3 + python3-websockets.
DOM_BIN="${TVBOX_KIOSK_DOMSTRIP_BIN:-/usr/local/bin/tvbox-kiosk-domstrip.py}"
start_domstrip() {
  command -v python3 >/dev/null 2>&1 || return 0
  [ -x "$DOM_BIN" ] || return 0
  [ "${TVBOX_DOMSTRIP_ENABLE:-0}" = "1" ] || return 0
  if pgrep -u "$(id -un)" -f "tvbox-kiosk-domstrip.py" >/dev/null 2>&1; then
    return 0
  fi
  # Pass through TVBOX_* vars explicitly: some launch paths do not preserve the full env.
  TVBOX_DEVTOOLS_PORT="$DEVTOOLS_PORT" \
  TVBOX_DOMSTRIP_URL_PREFIX="${TVBOX_DOMSTRIP_URL_PREFIX:-$STATE_URL_PREFIX}" \
  TVBOX_DOMSTRIP_START_DELAY_SEC="${TVBOX_DOMSTRIP_START_DELAY_SEC:-0}" \
  TVBOX_DOMSTRIP_INTERVAL_SEC="${TVBOX_DOMSTRIP_INTERVAL_SEC:-3}" \
  TVBOX_DOMSTRIP_MODE="${TVBOX_DOMSTRIP_MODE:-hide}" \
  TVBOX_DOMSTRIP_KEEP_SELECTOR="${TVBOX_DOMSTRIP_KEEP_SELECTOR:-}" \
  TVBOX_DOMSTRIP_SHADOW_HOST_SELECTOR="${TVBOX_DOMSTRIP_SHADOW_HOST_SELECTOR:-}" \
  TVBOX_DOMSTRIP_SELECTORS="${TVBOX_DOMSTRIP_SELECTORS:-}" \
  TVBOX_DOMSTRIP_HIDE_FIXED="${TVBOX_DOMSTRIP_HIDE_FIXED:-0}" \
  TVBOX_SCROLL_ENABLE="${TVBOX_SCROLL_ENABLE:-0}" \
  TVBOX_SCROLL_DX="${TVBOX_SCROLL_DX:-0}" \
  TVBOX_SCROLL_DY="${TVBOX_SCROLL_DY:-0}" \
  TVBOX_SCROLL_DELAY_SEC="${TVBOX_SCROLL_DELAY_SEC:-60}" \
  TVBOX_SCROLL_AGGRESSIVE="${TVBOX_SCROLL_AGGRESSIVE:-0}" \
  TVBOX_SCROLL_INTERVAL_SEC="${TVBOX_SCROLL_INTERVAL_SEC:-10}" \
  TVBOX_SCROLL_RESET="${TVBOX_SCROLL_RESET:-1}" \
  TVBOX_SCROLL_TARGET_SELECTOR_X="${TVBOX_SCROLL_TARGET_SELECTOR_X:-${TVBOX_SCROLL_TARGET_SELECTOR:-}}" \
  TVBOX_SCROLL_TARGET_SHADOW_HOST_SELECTOR_X="${TVBOX_SCROLL_TARGET_SHADOW_HOST_SELECTOR_X:-}" \
  TVBOX_SCROLL_TARGET_SELECTOR_Y="${TVBOX_SCROLL_TARGET_SELECTOR_Y:-}" \
  TVBOX_SCROLL_TARGET_SHADOW_HOST_SELECTOR_Y="${TVBOX_SCROLL_TARGET_SHADOW_HOST_SELECTOR_Y:-}" \
    nohup python3 "$DOM_BIN" >/dev/null 2>&1 &
}

stop_domstrip() {
  pkill -u "$(id -un)" -f "tvbox-kiosk-domstrip.py" >/dev/null 2>&1 || true
}

# After a crash, Chromium may leave Singleton* files pointing to a dead PID: next launch exits immediately (black screen).
cleanup_chromium_singleton() {
  sl="${HOME}/.config/chromium/SingletonLock"
  [ -e "$sl" ] || return 0
  t="$(readlink "$sl" 2>/dev/null || true)"
  pid="${t##*-}"
  if [ -n "$pid" ] && [ "$pid" -eq "$pid" ] 2>/dev/null; then
    if ! kill -0 "$pid" 2>/dev/null; then
      rm -f "${HOME}/.config/chromium/SingletonLock" "${HOME}/.config/chromium/SingletonCookie" "${HOME}/.config/chromium/SingletonSocket" 2>/dev/null || true
    fi
  fi
}

# Hide cursor (only once per X session).
if ! pgrep -u "$(id -un)" unclutter >/dev/null 2>&1; then
  if command -v unclutter-xfixes >/dev/null 2>&1; then
    unclutter-xfixes --timeout 1 --fork --ignore-scrolling --start-hidden >/dev/null 2>&1 || true
  elif command -v unclutter >/dev/null 2>&1; then
    unclutter -idle 0.5 -root >/dev/null 2>&1 &
  fi
fi

# Background refresh (one-time per script start).
REF="${TVBOX_KIOSK_REFRESH_SEC:-}"
case "$REF" in *[!0-9]*) REF="" ;; esac
if [ -n "$REF" ] && [ "$REF" -gt 0 ] 2>/dev/null && command -v xdotool >/dev/null 2>&1; then
  (
    export XAUTHORITY="${HOME}/.Xauthority"
    while sleep "$REF"; do
      wid=$(xdotool search --class Chromium 2>/dev/null | head -1)
      [ -n "$wid" ] && xdotool key --window "$wid" ctrl+r 2>/dev/null || true
    done
  ) &
fi

while :; do
  mode="$(read_mode)"
  U=""
  if [ -r "$UFILE" ]; then
    U=$(sed -n '1p' "$UFILE" | tr -d '\r' || true)
  fi
  [ -z "$U" ] && U="$DEF"

  automation_enabled=0
  if [ "$mode" = "monitor" ] && automation_matches_url "$U"; then
    automation_enabled=1
  fi

  if [ "$automation_enabled" = "0" ]; then
    # During interactive login or non-Solis pages we disable helpers.
    stop_domstrip
    stop_state_helpers
  else
    # Ensure helpers are running even if they crashed/were killed.
    start_state_saveloop || true
    start_domstrip || true
  fi

  if ! wait_for_x; then
    printf '%s wait_for_x failed (DISPLAY=%s)\n' "$(date -Is 2>/dev/null || date)" "$DISPLAY" >>"$LOG" 2>&1
    sleep 2
    continue
  fi

  cleanup_chromium_singleton
  set -- /usr/bin/chromium \
    --no-sandbox \
    --disable-gpu \
    --disable-dev-shm-usage \
    --no-first-run \
    --no-default-browser-check \
    --disable-sync \
    --disable-default-apps \
    --disable-background-networking \
    --disable-features=Translate \
    --lang=it \
    --kiosk \
    --start-fullscreen \
    --start-maximized \
    --force-device-scale-factor=1 \
    --window-size="$WINDOW_SIZE" \
    --window-position=0,0
  if [ "$automation_enabled" = "1" ]; then
    # DevTools is only needed for automation helpers; keep login/non-Solis pages simpler.
    set -- "$@" $DEVTOOLS_ARGS
  fi
  if [ -n "$EXT_ARGS" ]; then
    # shellcheck disable=SC2086
    set -- "$@" $EXT_ARGS
  fi
  if [ -n "$RPL_ARGS" ]; then
    set -- "$@" "$RPL_ARGS"
  fi
  set -- "$@" "$U"
  "$@" >>"$LOG" 2>&1 || true

  # Dopo ogni (ri)avvio, prova a ripristinare zoom+scroll una volta.
  # (se la pagina è in login, ci riproverà al prossimo restart del browser).
  if [ "$automation_enabled" = "1" ] && command -v python3 >/dev/null 2>&1 && [ -x "$STATE_BIN" ]; then
    TVBOX_DEVTOOLS_PORT="$DEVTOOLS_PORT" TVBOX_KIOSK_STATE_FILE="$STATE_FILE" TVBOX_KIOSK_URL_PREFIX="$STATE_URL_PREFIX" \
      nohup python3 "$STATE_BIN" restore-once >/dev/null 2>&1 &
  fi
  sleep 1
done
