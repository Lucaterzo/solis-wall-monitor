#!/usr/bin/env bash
# Sulla TV box, come root: autologin su tty1 + avvio X (startx) al login
# se esiste $HOME/.xinitrc. Consigliato: utente kiosk (es. admin) con sudo.
#
#   sudo bash scripts/box-tty1-autologin-startx.sh
#   sudo bash scripts/box-tty1-autologin-startx.sh --user admin
#   sudo bash scripts/box-tty1-autologin-startx.sh --user root
#
# Poi: imposta URL d'avvio con
#   /usr/local/bin/box-kiosk-page.sh -boot "https://..."
# Riprova il login su tty1 o: systemctl restart getty@tty1
#
set -euo pipefail

KUSER=admin
while [ "$#" -gt 0 ]; do
  case "$1" in
    --user) KUSER="${2:-}"; shift 2 ;;
    -h|--help)
      echo "Uso: $0 [ --user name ]  (default: admin)"
      exit 0
      ;;
    *) echo "Argomento sconosciuto: $1" >&2; exit 1 ;;
  esac
done

if [ "$(id -u)" -ne 0 ]; then
  echo "Eseguire come root" >&2
  exit 1
fi

if [ "$KUSER" = root ]; then
  :
elif getent passwd "$KUSER" >/dev/null; then
  if ! id -nG "$KUSER" 2>/dev/null | tr ' ' '\n' | grep -qxF sudo; then
    if getent group sudo >/dev/null; then
      usermod -aG sudo "$KUSER" && echo "Aggiunto $KUSER al gruppo sudo"
    fi
  fi
else
  echo "Utente $KUSER inesistente: crea l'utente o usa --user" >&2
  exit 1
fi

AGETTY_HELPER=/usr/local/sbin/box-tvbox-agetty-tty1.sh
GETTY_D=/etc/systemd/system/getty@tty1.service.d
CONF="$GETTY_D/autologin.conf"
mkdir -p /usr/local/sbin
# Shell wrapper: gli argomenti a agetty non passano (corretti) in ExecStart se -o '...' è in .conf
cat >"$AGETTY_HELPER" <<'AGWRAP'
#!/bin/sh
# Generato da box-tty1-autologin-startx.sh
export TERM=${TERM:-linux}
exec /sbin/agetty -a KUSER_PLACE --noclear - "$TERM"
AGWRAP
sed -i "s/KUSER_PLACE/${KUSER}/g" "$AGETTY_HELPER"
chmod 750 "$AGETTY_HELPER"
# Il tty resta TTYPath=/dev/%I (cfr. getty@.service Debian 12)
mkdir -p "$GETTY_D"
cat >"$CONF" <<EOF
# Aggiunto da box-tty1-autologin-startx.sh
[Service]
ExecStart=
ExecStart=-$AGETTY_HELPER
EOF

MARK="# tvbox: startx su tty1 (box-tty1-autologin-startx)"
if [ "$KUSER" = root ]; then
  PROFILE=/root/.profile
else
  PROFILE="/home/${KUSER}/.profile"
fi

if [ ! -f "$PROFILE" ]; then
  touch "$PROFILE"
  chown "$KUSER:" "$PROFILE" 2>/dev/null || true
fi

if grep -qF "$MARK" "$PROFILE" 2>/dev/null; then
  echo "Blocco $MARK già presente in $PROFILE"
else
  {
    echo ""
    echo "$MARK"
    if [ "$KUSER" = root ]; then
      cat <<'B'
if [ -z "${DISPLAY:-}" ] && [ "${USER:-}" = "root" ] && [ "$(tty 2>/dev/null || true)" = "/dev/tty1" ] && [ -f "$HOME/.xinitrc" ]; then
  exec startx
fi
B
    else
      # printf evita l'heredoc senza quote (che eseguirebbe $(tty) mentre scriviamo)
      printf '%s\n' \
        'if [ -z "${DISPLAY:-}" ] && [ "${USER:-}" = "'"$KUSER"'" ] && [ "$(tty 2>/dev/null || true)" = "/dev/tty1" ] && [ -f "$HOME/.xinitrc" ]; then' \
        '  exec startx' \
        'fi'
    fi
    echo "# /tvbox startx"
  } >>"$PROFILE"
  chown "$KUSER:" "$PROFILE" 2>/dev/null || true
  echo "Appeso blocco startx a $PROFILE"
fi

systemctl daemon-reload
systemctl restart "getty@tty1.service"
echo "OK: autologin $KUSER su tty1; al login parte startx se ~/.xinitrc esiste."
echo "Imposta l'URL: /usr/local/bin/box-kiosk-page.sh -boot 'https://...' (stessa home di $KUSER, vedi KIOSK_HOME= nel --help dello script)"
if ! command -v sudo >/dev/null 2>&1; then
  echo "Nota: installa il pacchetto sudo per usare il gruppo sudo: apt install sudo" >&2
fi
if [ "$KUSER" != root ] && ! command -v startx >/dev/null 2>&1; then
  echo "Nota: serve lo stack X per startx (es. apt install xinit x11-xserver-utils xorg openbox)" >&2
fi
