#!/usr/bin/env bash
# tvbox-relay.sh — Eseguire SULLA VPS. Si collega via SSH alla TV box e
# apre l'URL in Chromium kiosk (stesso effetto di box-page.sh in locale).
#
# Uso:
#   TVBOX_SSH=box ./tvbox-relay.sh "https://glances.lucacapuozzo.it"
#   TVBOX_SSH=box ./tvbox-relay.sh -boot "esempio.com"
#
# TVBOX_SSH: host SSH della box (deve funzionare *dalla* VPS: chiave, ~/.ssh/config).
# Sulla TV deve esistere box-kiosk-page.sh (default /usr/local/bin/box-kiosk-page.sh).
# Stesse convenzioni di box-page.sh: KIOSK_HOME (default /home/admin), opz. KIOSK_USER.
# BOX_KIOSK_SCRIPT: path sul *remoto* (la TV), se non usi il default.
# Copia tvbox-relay in ~/bin/ sulla VPS: chmod +x tvbox-relay.sh
#
set -euo pipefail

TVBOX_SSH="${TVBOX_SSH:-box}"
BOOT=0
URL=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    -boot|--boot) BOOT=1; shift ;;
    --save) BOOT=1; shift ;;
    -h|--help)
      echo "Uso: $0 [ -boot ] <URL|host>"
      echo "  (default) temporaneo;  -boot = persiste in .xinitrc sulla TV"
      echo "Variabili: TVBOX_SSH=host (default: box)   KIOSK_HOME=…   KIOSK_USER=… (opz.)"
      echo "           BOX_KIOSK_SCRIPT=path (sulla TV, default: /usr/local/bin/box-kiosk-page.sh)"
      exit 0
      ;;
    -*)
      echo "Argomento sconosciuto: $1" >&2
      exit 1
      ;;
    *)
      if [ -n "${URL:-}" ]; then
        echo "Troppi argomenti" >&2
        exit 1
      fi
      URL="$1"
      shift
      ;;
  esac
done

if [ -z "${URL:-}" ]; then
  echo "Uso: $0 [ -boot ] <URL|host>" >&2
  exit 1
fi
case "$URL" in
  http://*|https://*) ;;
  *) URL="https://${URL}" ;;
esac
case "$URL" in
  http://*|https://*) ;;
  *)
    echo "URL non valido: $URL" >&2
    exit 1
    ;;
esac

RK="${BOX_KIOSK_SCRIPT:-/usr/local/bin/box-kiosk-page.sh}"
KIOSK_H="${KIOSK_HOME:-/home/admin}"
REL_ENV=(env "KIOSK_HOME=$KIOSK_H")
if [ -n "${KIOSK_USER:-}" ]; then
  REL_ENV+=("KIOSK_USER=$KIOSK_USER")
fi
if [ "$BOOT" = 1 ]; then
  exec ssh -o BatchMode=yes -o ConnectTimeout=25 -o ServerAliveInterval=5 \
    "$TVBOX_SSH" "${REL_ENV[@]}" bash "$RK" -boot "$URL"
else
  exec ssh -o BatchMode=yes -o ConnectTimeout=25 -o ServerAliveInterval=5 \
    "$TVBOX_SSH" "${REL_ENV[@]}" bash "$RK" "$URL"
fi
