#!/usr/bin/env bash
# Run ON THE TV BOX (Chromium kiosk on DISPLAY=:0).
# Typical installation (from this repo root):
#   scp lib/kiosk/box-kiosk-page.sh lib/kiosk/tvbox-kiosk-loop.sh root@box:~/ \\
#     && ssh root@box 'install -m755 ~/box-kiosk-page.sh ~/tvbox-kiosk-loop.sh /usr/local/bin/'
#
# Usage (via SSH from your network):
#   bash .../box-kiosk-page.sh "example.com"                 # one-shot (writes ~/.tvbox-kiosk-url; loop restarts Chromium)
#   bash .../box-kiosk-page.sh -boot "https://example.com"   # same + persist for the next startx
# (host without scheme → https://; --save is an alias for -boot)
#
# --- admin vs root (avoid surprises) ---
# - GUI session: almost always user **admin** (tty1 + startx). The long URL lives in **KIOSK_HOME/.tvbox-kiosk-url**
#   (not duplicated in .xinitrc).
# - **Keys / maintenance** (install into /usr/local/bin, pkill all Chromium, systemd): prefer **ssh root@box**.
# - **open-page.sh** (repo) / this script remotely: always passes **KIOSK_HOME=/home/admin** (default). SSH `box` as admin is fine:
#   this script receives KIOSK_HOME and if you're root it will **chown** files to the home owner.
# - If you connect as **ssh root@box** without KIOSK_HOME, and X is already running as admin, we detect the home via Xorg;
#   when in doubt: **env KIOSK_HOME=/home/admin KIOSK_USER=admin** bash …/box-kiosk-page.sh "URL"
#
# Optional in .xinitrc before the loop: TVBOX_KIOSK_REFRESH_SEC=N (xdotool), TVBOX_RENDERER_PROCESS_LIMIT=N
# (heavy sites, e.g. Solis; see tvbox-kiosk-loop.sh).
# Page state: TVBOX_ZOOM_FACTOR=1.25 + tvbox-kiosk-state.py (saves/restores scroll across reboot).
#
# Note: .xinitrc should not use a direct \"exec chromium\" — otherwise pkill closes the whole X session.
# With TVBOX_KIOSK_LOOP you use tvbox-kiosk-loop.sh (argv is only a fallback if .tvbox-kiosk-url is empty).
#
# Local scripts (Mac-side open-page.sh, tvbox-relay.sh) call this same remote path.
#
set -euo pipefail

BOOT=0
URL=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help)
      echo "Usage: $0 [ -boot ] <URL|host>"
      echo "  (no -boot)      open the page now (~/.tvbox-kiosk-url; loop restarts Chromium)"
      echo "  -boot / --save  also persists for the next startx (updates \$KIOSK_HOME/.xinitrc if needed)"
      echo "  KIOSK_HOME=path  startx session home (default: \$HOME)  |  KIOSK_USER=name  override (otherwise derived from home owner)"
      echo "  TVBOX_KIOSK_REFRESH_SEC=N  refresh page every N seconds (requires xdotool on the box)"
      exit 0
      ;;
    -boot|--boot|--save) BOOT=1; shift ;;
    -*)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
    *)
      if [ -n "${URL}" ]; then
        echo "Too many arguments" >&2
        exit 1
      fi
      URL="$1"
      shift
      ;;
  esac
done

if [ -z "${URL}" ]; then
  echo "Usage: $0 [ -boot ] <URL|host>" >&2
  exit 1
fi
case "$URL" in
  http://*|https://*) ;;
  *) URL="https://${URL}" ;;
esac
case "$URL" in
  http://*|https://*) ;;
  *)
    echo "URL non valido dopo la normalizzazione: $URL" >&2
    exit 1
    ;;
esac

KIOSK_HOME="${KIOSK_HOME:-$HOME}"
# SSH come root senza KIOSK_HOME: $HOME è /root ma X su :0 è quasi sempre di un altro utente (es. admin).
if [ "$(id -u)" = 0 ] && [ "$KIOSK_HOME" = "/root" ]; then
  xu="$(ps -o user= -C Xorg 2>/dev/null | awk 'NR==1{gsub(/^[[:space:]]+|[[:space:]]+$/, "", $0); print}')"
  if [ -n "$xu" ] && [ "$xu" != "root" ]; then
    xh="$(getent passwd "$xu" | cut -d: -f6)"
    [ -n "$xh" ] && KIOSK_HOME="$xh"
  fi
fi
if [ -z "${KIOSK_USER:-}" ]; then
  if [ -d "$KIOSK_HOME" ]; then
    KIOSK_USER="$(stat -c '%U' "$KIOSK_HOME" 2>/dev/null || true)"
  fi
fi
if [ -z "${KIOSK_USER:-}" ] || [ "$KIOSK_USER" = "UNKNOWN" ]; then
  KIOSK_USER="$(getent passwd | awk -F: -v h="$KIOSK_HOME" '$6==h{print $1; exit}')"
fi
KIOSK_USER="${KIOSK_USER:-root}"
XINIT="${KIOSK_HOME}/.xinitrc"
URLFILE="${KIOSK_HOME}/.tvbox-kiosk-url"
LOOP_BIN="${TVBOX_KIOSK_LOOP:-/usr/local/bin/tvbox-kiosk-loop.sh}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Scrive ~/.tvbox-kiosk-url come utente kiosk (evita file di root non scrivibile da admin).
write_tvbox_urlfile() {
  mkdir -p "$(dirname "$URLFILE")" || return 1
  local tmp="${URLFILE}.tmp.$$"
  printf '%s\n' "$URL" >"$tmp" || return 1
  chmod 644 "$tmp" 2>/dev/null || true
  if [ "$(id -u)" = 0 ] && [ "${KIOSK_USER}" != "root" ]; then
    chown "${KIOSK_USER}:${KIOSK_USER}" "$tmp" 2>/dev/null || true
  fi
  mv -f "$tmp" "$URLFILE" || return 1
}

install_tvbox_kiosk_loop() {
  if [ -x "$LOOP_BIN" ]; then
    return 0
  fi
  if [ -f "${SCRIPT_DIR}/tvbox-kiosk-loop.sh" ]; then
    cp "${SCRIPT_DIR}/tvbox-kiosk-loop.sh" "$LOOP_BIN" && chmod 755 "$LOOP_BIN"
    return 0
  fi
  echo "Manca lo script loop: installa tvbox-kiosk-loop.sh come $LOOP_BIN (stessa directory di questo script va bene)." >&2
  exit 1
}

migrate_xinit_to_kiosk_loop() {
  [ -f "$XINIT" ] || return 0
  if grep -qF 'TVBOX_KIOSK_LOOP' "$XINIT" 2>/dev/null; then
    return 0
  fi
  el="$(grep -nE '^exec[[:space:]]+(/usr/bin/)?chromium' "$XINIT" | head -1 | cut -d: -f1 || true)"
  [ -n "${el:-}" ] || return 0
  # Fallback se ~/.tvbox-kiosk-url fosse vuoto: l'URL richiesto in questa invocazione (file è già stato scritto sopra).
  cp -a "$XINIT" "${XINIT}.bak-pre-tvbox-loop-$(date +%Y%m%d%H%M%S)"
  {
    head -n "$((el - 1))" "$XINIT"
    printf '\n# TVBOX_KIOSK_LOOP — URL in %s (lunghi URL solo lì, non in .xinitrc)\n' "$URLFILE"
    printf 'exec %q\n' "$LOOP_BIN"
  } >"${XINIT}.new"
  mv "${XINIT}.new" "$XINIT"
  chmod 755 "$XINIT" 2>/dev/null || true
  echo "Migrato $XINIT al loop kiosk (backup .bak-pre-tvbox-loop-*). URL: $URLFILE"
}

write_xinitrc_template_loop() {
  mkdir -p "$(dirname "$1")"
  cat >"$1" <<EOF
#!/bin/sh
# Modello kiosk TVBOX_KIOSK_LOOP — URL in ${URLFILE} (prima riga; niente URL qui = niente duplicati lunghi)
# export TVBOX_KIOSK_REFRESH_SEC=300
# export TVBOX_RENDERER_PROCESS_LIMIT=0   # solo se vuoi il default Chromium (il loop usa già 10 se non imposti nulla)
# export TVBOX_ZOOM_FACTOR=1.25           # zoom browser per Solis (esempio)
openbox &
sleep 1
exec ${LOOP_BIN}
EOF
  chmod 755 "$1" 2>/dev/null || true
}

install_tvbox_kiosk_loop
write_tvbox_urlfile

if [ "$BOOT" = 1 ]; then
  mkdir -p "$(dirname "$XINIT")"
  if [ ! -f "$XINIT" ]; then
    write_xinitrc_template_loop "$XINIT"
    echo "Creato $XINIT (loop kiosk)"
  elif grep -qF 'TVBOX_KIOSK_LOOP' "$XINIT"; then
    echo "Boot: URL salvato in $URLFILE"
  elif grep -qE '^exec[[:space:]]+(/usr/bin/)?chromium' "$XINIT"; then
    migrate_xinit_to_kiosk_loop
  elif grep -qE '^[[:space:]]*https?://' "$XINIT"; then
    awk -v u="$URL" '
      { lines[NR] = $0 }
      END {
        for (i = NR; i >= 1; i--) {
          if (lines[i] ~ /^[[:space:]]*https?:\/\//) {
            if (match(lines[i], /^[[:space:]]+/))
              sp = substr(lines[i], 1, RLENGTH)
            else
              sp = "  "
            lines[i] = sp u
            break
          }
        }
        for (i = 1; i <= NR; i++) print lines[i]
      }
    ' "$XINIT" >"${XINIT}.new" && mv "${XINIT}.new" "$XINIT"
    echo "URL salvato in $XINIT (schema legacy a riga https)"
  else
    write_xinitrc_template_loop "$XINIT"
    echo "Sostituito $XINIT (modello loop kiosk)"
  fi
fi

# Anche senza -boot: una tantum migra .xinitrc se ancora "exec chromium" senza marker
migrate_xinit_to_kiosk_loop

xinit_uses_loop=0
if [ -f "$XINIT" ] && grep -qF 'TVBOX_KIOSK_LOOP' "$XINIT" 2>/dev/null; then
  xinit_uses_loop=1
fi

set +e
pkill -u "$KIOSK_USER" -x chromium 2>/dev/null
pkill -u "$KIOSK_USER" -f '/usr/lib/chromium/chromium' 2>/dev/null
set -e
sleep 1

export DISPLAY=:0
LOG=/tmp/box-page-chromium.log
: >>"$LOG"
chmod 666 "$LOG" 2>/dev/null || true

# Default finestra Chromium. Overridable (es. "1280,720").
# Nota: se la risoluzione X non coincide, forzare window-size può creare bande nere.
WINDOW_SIZE="${TVBOX_WINDOW_SIZE:-1280,720}"

if [ "$xinit_uses_loop" = 1 ]; then
  # Il loop kiosk è già in esecuzione: qui possiamo avviare unclutter-xfixes se mancava (es. dopo upgrade senza riavvio X).
  if command -v unclutter-xfixes >/dev/null 2>&1 && ! pgrep -u "$KIOSK_USER" unclutter >/dev/null 2>&1; then
    if [ "$(id -un)" = "$KIOSK_USER" ]; then
      DISPLAY=:0 XAUTHORITY="${KIOSK_HOME}/.Xauthority" unclutter-xfixes --timeout 1 --fork --ignore-scrolling --start-hidden >/dev/null 2>&1 || true
    elif [ "$(id -u)" = 0 ]; then
      runuser -u "$KIOSK_USER" -- env DISPLAY=:0 "XAUTHORITY=${KIOSK_HOME}/.Xauthority" unclutter-xfixes --timeout 1 --fork --ignore-scrolling --start-hidden >/dev/null 2>&1 || true
    else
      sudo -n -u "$KIOSK_USER" -- env DISPLAY=:0 "XAUTHORITY=${KIOSK_HOME}/.Xauthority" unclutter-xfixes --timeout 1 --fork --ignore-scrolling --start-hidden >/dev/null 2>&1 || true
    fi
  fi
  echo "URL aggiornato in $URLFILE — il loop kiosk riavvierà Chromium (DISPLAY=$DISPLAY, KIOSK_USER=$KIOSK_USER)"
  exit 0
fi

# Stessi flag Chromium di tvbox-kiosk-loop.sh (percorso legacy senza loop).
if ! pgrep -u "$KIOSK_USER" unclutter >/dev/null 2>&1; then
  if command -v unclutter-xfixes >/dev/null 2>&1; then
    if [ "$(id -un)" = "$KIOSK_USER" ]; then
      DISPLAY="$DISPLAY" XAUTHORITY="${KIOSK_HOME}/.Xauthority" unclutter-xfixes --timeout 1 --fork --ignore-scrolling --start-hidden >/dev/null 2>&1 || true
    elif [ "$(id -u)" = 0 ]; then
      runuser -u "$KIOSK_USER" -- env DISPLAY="$DISPLAY" "XAUTHORITY=${KIOSK_HOME}/.Xauthority" unclutter-xfixes --timeout 1 --fork --ignore-scrolling --start-hidden >/dev/null 2>&1 || true
    else
      sudo -n -u "$KIOSK_USER" -- env DISPLAY="$DISPLAY" "XAUTHORITY=${KIOSK_HOME}/.Xauthority" unclutter-xfixes --timeout 1 --fork --ignore-scrolling --start-hidden >/dev/null 2>&1 || true
    fi
  elif command -v unclutter >/dev/null 2>&1; then
    if [ "$(id -un)" = "$KIOSK_USER" ]; then
      DISPLAY="$DISPLAY" XAUTHORITY="${KIOSK_HOME}/.Xauthority" unclutter -idle 0.5 -root >/dev/null 2>&1 &
    elif [ "$(id -u)" = 0 ]; then
      runuser -u "$KIOSK_USER" -- env DISPLAY="$DISPLAY" "XAUTHORITY=${KIOSK_HOME}/.Xauthority" unclutter -idle 0.5 -root >/dev/null 2>&1 &
    else
      sudo -n -u "$KIOSK_USER" -- env DISPLAY="$DISPLAY" "XAUTHORITY=${KIOSK_HOME}/.Xauthority" unclutter -idle 0.5 -root >/dev/null 2>&1 &
    fi
  fi
fi

chromium_q=(env "DISPLAY=$DISPLAY" "HOME=$KIOSK_HOME" /usr/bin/chromium
  --no-sandbox
  --disable-gpu
  --disable-dev-shm-usage
  --no-first-run
  --no-default-browser-check
  --disable-sync
  --disable-default-apps
  --disable-background-networking
  --disable-features=Translate
  --lang=it
  --kiosk
  --start-fullscreen
  --force-device-scale-factor=1
  --window-size="$WINDOW_SIZE"
  --window-position=0,0
  "$URL")

if [ "$(id -un)" = "$KIOSK_USER" ]; then
  nohup "${chromium_q[@]}" </dev/null >>"$LOG" 2>&1 &
elif [ "$(id -u)" = 0 ]; then
  nohup runuser -u "$KIOSK_USER" -- "${chromium_q[@]}" </dev/null >>"$LOG" 2>&1 &
else
  nohup sudo -n -u "$KIOSK_USER" -- "${chromium_q[@]}" </dev/null >>"$LOG" 2>&1 &
fi

echo "Aperta sulla box: $URL (DISPLAY=$DISPLAY, KIOSK_USER=$KIOSK_USER)"
