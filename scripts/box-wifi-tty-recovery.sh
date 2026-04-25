#!/usr/bin/env bash
# TTY, root: wpa "ok" a livello file ma nessun IPv4 — ordine: ferma conflitti,
# avvia wpa (nl80211, poi wext se serve), aspetta COMPLETED, poi dhclient.
#
#   IFACE=wlan0 bash box-wifi-tty-recovery.sh
#
# Copia con usb da un altro PC, oppure digita:  nano + incolla, chmod +x
set -euo pipefail

IFACE="${IFACE:-wlan0}"
WPA_CAND=(
  /etc/wpa_supplicant/wpa_supplicant-wlan0.conf
  /etc/wpa_supplicant/wpa_supplicant.conf
  "/etc/wpa_supplicant/wpa_supplicant-${IFACE}.conf"
)
CONF=""
for c in "${WPA_CAND[@]}"; do
  if [ -f "$c" ]; then
    CONF=$c
    break
  fi
done
if [ -z "$CONF" ]; then
  echo "Nessun wpa in: ${WPA_CAND[*]}" >&2
  exit 1
fi
if [ "${EUID:-0}" -ne 0 ]; then
  echo "Serve root" >&2
  exit 1
fi

echo "Uso: $CONF su $IFACE"
echo

echo "== rfkill + link =="
rfkill unblock all 2>/dev/null || true
ip link set "$IFACE" up 2>/dev/null || { echo "Interfaccia $IFACE inesistente" >&2; exit 1; }

echo "== fermo: wpa, dhclient, NM (stesso radio; evita doppi DHCP) =="
for s in wpa_supplicant@wlan0 wpa_supplicant@wlan1 NetworkManager; do
  systemctl stop "$s" 2>/dev/null || true
done
pkill -f "wpa_supplicant.*-i[[:space:]]*${IFACE}" 2>/dev/null || pkill wpa_supplicant 2>/dev/null || true
pkill "dhclient" 2>/dev/null || true
sleep 1

wpa_and_wait() {
  local d="$1"
  echo
  echo "== wpa: driver -D${d} =="
  wpa_supplicant -B -D"$d" -i "$IFACE" -c "$CONF" || { echo "wpa supplicant non partito" >&2; return 1; }
  for _ in $(seq 1 25); do
    if command -v wpa_cli >/dev/null 2>&1; then
      if wpa_cli -i "$IFACE" status 2>/dev/null | grep -q 'wpa_state=COMPLETED'; then
        wpa_cli -i "$IFACE" status
        return 0
      fi
    else
      sleep 2
      echo "(wpa_cli assente, salto al DHCP dopo 5s)"
      sleep 3
      return 0
    fi
    sleep 1
  done
  wpa_cli -i "$IFACE" status 2>/dev/null || true
  return 1
}

if ! wpa_and_wait nl80211; then
  echo "---- nl80211 non arriva a COMPLETED; provo wext ----"
  pkill wpa_supplicant 2>/dev/null || true
  sleep 2
  wpa_and_wait wext || { echo "Anche wext non associa. Controlla PSK, SSID, e dmesg." >&2; exit 1; }
fi

echo
echo "== DHCP (richiede dhclient o dhcpcd installato) =="
if command -v dhclient >/dev/null 2>&1; then
  dhclient -4 -1 -v -pf /run/dhclient."${IFACE}".pid -lf /var/lib/dhcp/dhclient."${IFACE}".leases "$IFACE" 2>&1 || true
elif command -v dhcpcd >/dev/null 2>&1; then
  dhcpcd -4 -L -t 20 "$IFACE" 2>&1 || true
else
  echo "Manca sia dhclient (isc-dhcp-client) che dhcpcd: senza rete, monta un USB con .deb o usa IP statico sotto" >&2
fi

echo
echo "== risultato =="
ip -4 addr show dev "$IFACE" || true
ip -4 route | head
echo
if ip -4 -o addr show dev "$IFACE" 2>/dev/null | grep -q .; then
  echo "Se vedi un indirizzo nella tua LAN, prova:  ping -c1 1.1.1.1  e  ping -c1 IP_DEL_TUO_PC"
  echo "Poi:  systemctl start ssh  (e riattiva wpa+networkd come in scripts/box-wifi-persist.sh)"
  exit 0
fi
echo "Nessun IPv4."
echo
echo "Se wpa_state era COMPLETED ma non c'è IP:"
echo "  - Router fermo sul DHCP, MAC filtrato, o serve route manuale."
echo "  - IP statico (adatta 192.168.x):"
echo "      ip addr add 192.168.1.90/24 dev $IFACE"
echo "      ip r add default via 192.168.1.1"
exit 1
