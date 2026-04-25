#!/usr/bin/env bash
# Installazione WiFi persistente su Debian 12+ (tvbox / headless).
# - wpa_supplicant: driver **nl80211** (interfaccia netlink; non il vecchio wext “wireless ext”).
#   Il messaggio tipo “n180211”/nl80211 vs wpa: qui si forza *nel demone* l’opzione -Dnl80211
#   se il template ufficiale non la include già.
# - DHCP: systemd-networkd sull’interfaccia scelta (evita concorrenti su wlan0 + timeout infiniti).
# - wpa_supplicant@wlan1: se usi solo wlan0, spesso l’altra istanza fallisce a ogni boot (v. docs/system-info.md):
#   l’opzione predefinita la maschera; usa --no-mask-wlan1 se servono entrambe.
#
# Esempio (root sulla box, dalla cartella o con path pieno):
#   ./box-wifi-persist.sh --ssid "Rete" --password 'segreto'
#   printf %s 'segreto' | ./box-wifi-persist.sh --ssid "Rete" --password-stdin
#
# WIFACE=wlan0  COUNTRY=IT
# Dopo: reboot, poi  ip -4 a show dev wlan0  e  ping -c1 1.1.1.1
set -euo pipefail

WIFACE="${WIFACE:-wlan0}"
COUNTRY="${COUNTRY:-IT}"
MASK_WLAN1=1
SSID=""
PSK=""

usage() {
  echo "Uso: $0 --ssid <SSID> (--password <PSK> | --password-stdin) [opzioni]" >&2
  echo "  --iface <dev>    default: $WIFACE" >&2
  echo "  --country <CC>   default: $COUNTRY" >&2
  echo "  --no-mask-wlan1  non mascherare wpa@wlan1" >&2
  echo "  --no-override    non aggiungere override -Dnl80211 a wpa" >&2
  exit 1
}

for arg in "$@"; do
  if [ "$arg" = "-h" ] || [ "$arg" = "--help" ]; then
    usage
  fi
done

NO_WPA_OVERRIDE=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --ssid) SSID="${2?}"; shift 2 ;;
    --password) PSK="${2?}"; shift 2 ;;
    --password-stdin) read -r PSK; shift ;;
    --iface) WIFACE="${2?}"; shift 2 ;;
    --country) COUNTRY="${2?}"; shift 2 ;;
    --no-mask-wlan1) MASK_WLAN1=0; shift ;;
    --no-override) NO_WPA_OVERRIDE=1; shift ;;
    *) echo "Argomento sconosciuto: $1" >&2; usage ;;
  esac
done

if [ -z "$SSID" ]; then
  echo "Manca --ssid" >&2
  usage
fi
if [ -z "${PSK:-}" ] && [ ! -t 0 ]; then
  read -r PSK
fi
if [ -z "${PSK:-}" ]; then
  echo "Manca --password, --password-stdin, o PSK su stdin" >&2
  usage
fi

if [ "${EUID:-0}" -ne 0 ]; then
  echo "Eseguire come root" >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq wpasupplicant wireless-tools iw rfkill
if ! command -v systemctl >/dev/null 2>&1; then
  echo "systemd mancante" >&2
  exit 1
fi
if ! dpkg -l systemd-networkd 2>/dev/null | grep -q ^ii; then
  apt-get install -y -qq systemd-networkd
fi

# NetworkManager + networkd sullo stesso link = race, DHCP che non arriva, “nessun IP”
if systemctl is-active --quiet NetworkManager 2>/dev/null; then
  echo "Fermo e disattivo NetworkManager (conflitta con systemd-networkd su $WIFACE)."
  systemctl stop NetworkManager
  systemctl disable NetworkManager
fi

# dhcpcd: non disattivare in blocco (potresti usare eth0 con dhcpcd)
if systemctl is-active --quiet dhcpcd 2>/dev/null; then
  echo "Nota: dhcpcd è attivo. Se vedi ancora doppi DHCP, commenta l'interfaccia $WIFACE in /etc/dhcpcd.conf o disattiva il servizio; non lo modifico in automatico."
fi

run_dir="/run/wpa_supplicant"
conf="/etc/wpa_supplicant/wpa_supplicant-${WIFACE}.conf"
mkdir -p /etc/wpa_supplicant
umask 0177
if command -v wpa_passphrase >/dev/null 2>&1; then
  {
    echo "ctrl_interface=DIR=$run_dir GROUP=netdev"
    echo "update_config=1"
    echo "country=$COUNTRY"
    echo
    wpa_passphrase "$SSID" "$PSK" | sed '/^\s*#psk="/d'
  } > "$conf"
else
  {
    echo "ctrl_interface=DIR=$run_dir GROUP=netdev"
    echo "update_config=1"
    echo "country=$COUNTRY"
    echo
    echo "network={"
    echo "    ssid=\"$SSID\""
    echo "    psk=\"$PSK\""
    echo "}"
  } > "$conf"
fi
chmod 600 "$conf"
chown root:root "$conf"

# Eredita la riga ExecStart del template (DBUS/notify) e aggiunge -Dnl80211 se manca
WPA_SVC_FILE=""
for f in /lib/systemd/system/wpa_supplicant@.service /usr/lib/systemd/system/wpa_supplicant@.service; do
  if [ -f "$f" ]; then
    WPA_SVC_FILE=$f
    break
  fi
done
if [ "$NO_WPA_OVERRIDE" = 0 ] && [ -n "$WPA_SVC_FILE" ]; then
  ex=$(grep -m1 '^ExecStart=' "$WPA_SVC_FILE" | sed 's/^ExecStart=//')
  if [ -z "$ex" ]; then
    ex="/usr/sbin/wpa_supplicant -u -s -O DIR=/run/wpa_supplicant GROUP=netdev -c /etc/wpa_supplicant/wpa_supplicant-%I.conf -i%I"
  fi
  if ! echo "$ex" | grep -qE ' -D[a-z0-9_]+' && ! echo "$ex" | grep -q -- '-Dnl80211' && ! echo "$ex" | grep -q -- '-Dwext'; then
    ex="${ex} -Dnl80211"
  fi
  if [ -n "$ex" ]; then
    override_dir="/etc/systemd/system/wpa_supplicant@${WIFACE}.service.d"
    mkdir -p "$override_dir"
    {
      echo "# nl80211 = driver netlink (sconsigliato wext su driver moderni)"
      echo "[Service]"
      echo "ExecStart="
      # shellcheck disable=SC2016
      echo "ExecStart=$ex"
    } > "${override_dir}/override.conf"
  fi
fi

# Maschera wpa@wlan1 se non usata: evita unit failed e attese
if [ "$MASK_WLAN1" = 1 ] && [ "$WIFACE" = "wlan0" ] && [ -e /sys/class/net/wlan1 ]; then
  if systemctl list-unit-files "wpa_supplicant@wlan1.service" 2>/dev/null | grep -q wpa; then
    systemctl stop "wpa_supplicant@wlan1.service" 2>/dev/null || true
    systemctl disable "wpa_supplicant@wlan1.service" 2>/dev/null || true
    systemctl mask --now "wpa_supplicant@wlan1.service" 2>/dev/null || true
  fi
fi

net_file="/etc/systemd/network/25-tvbox-wifi.network"
cat > "$net_file" <<NET
[Match]
Name=$WIFACE

[Network]
DHCP=yes
NET

systemctl unmask wpa_supplicant 2>/dev/null || true
systemctl unmask "wpa_supplicant@${WIFACE}.service" 2>/dev/null || true
systemctl enable "wpa_supplicant@${WIFACE}.service"
systemctl enable systemd-networkd.service

# stub-resolv: opzionale; se già usi resolv manuale, non toccare
if [ ! -L /etc/resolv.conf ] && [ -d /run/systemd/resolve ] && [ -f /usr/lib/systemd/systemd-resolved ]; then
  systemctl enable systemd-resolved
  [ -L /etc/resolv.conf ] || true
  # non forzare il symlink se l'utente ha /etc/resolv.conf statico
  if [ ! -s /etc/resolv.conf ] 2>/dev/null; then
    ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
  fi
  systemctl start systemd-resolved 2>/dev/null || true
fi

systemctl daemon-reload
systemctl start systemd-networkd
systemctl restart "wpa_supplicant@${WIFACE}.service" || {
  echo "wpa non avviato; vedi: journalctl -b -u wpa_supplicant@${WIFACE} -n 60" >&2
}
/usr/sbin/rfkill unblock wifi 2>/dev/null || true
/usr/sbin/rfkill unblock all 2>/dev/null || true
sleep 2

addr=""
for _ in 1 2 3 4 5 6 7 8; do
  addr=$(ip -4 -o addr show dev "$WIFACE" 2>/dev/null | awk '{print $4}' | head -1)
  if [ -n "$addr" ]; then
    break
  fi
  sleep 2
done

echo
echo "== wpa (istanza) e networkd =="
systemctl is-active "wpa_supplicant@${WIFACE}" 2>/dev/null || true
systemctl is-active systemd-networkd 2>/dev/null || true
echo
if [ -n "$addr" ]; then
  echo "OK — $WIFACE: $addr"
else
  echo "Nessun IPv4 su $WIFACE. Controlla log wpa: journalctl -b -u wpa_supplicant@${WIFACE} -n 100"
  echo "Esegui anche:  bash $(dirname "$0")/box-wifi-diagnose.sh"
  ip -4 addr show dev "$WIFACE" 2>/dev/null || true
  exit 1
fi
echo "Persistente dopo reboot. Se nl80211 non va (driver particolare), rilancia con --no-override e, se necessario, aggiungi -Dwext nel drop-in a mano."
exit 0
