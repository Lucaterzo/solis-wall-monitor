#!/usr/bin/env bash
# TTY, root: Ethernet collegata ma nessun IPv4 — verifica link fisico, alza iface, DHCP, fallback statico.
#
#   IFACE=eth0 bash box-eth-tty-recovery.sh
#   (su alcune board: enp* — lo script cerca l'ultima "UP" o usa eth0)
set -euo pipefail

if [ "${EUID:-0}" -ne 0 ]; then
  echo "Root richiesto" >&2
  exit 1
fi

echo "=== 1) Interfacce (nome reale, stato) ==="
ip -br link
echo

IFACE="${IFACE:-}"
if [ -z "$IFACE" ]; then
  for d in eth0 enp0s3 enp0s1 end0; do
    if [ -d "/sys/class/net/$d" ]; then
      IFACE=$d
      break
    fi
  done
  IFACE=${IFACE:-eth0}
fi

echo "Uso interfaccia: $IFACE (override: IFACE=...)"
if ! [ -d "/sys/class/net/$IFACE" ]; then
  echo "Non esiste $IFACE. Scegli un nome da 'ip -br link' (es. eth0, end0, enp0s...)" >&2
  exit 1
fi

echo "=== 2) Fermo conflitti (NM / vecchi dhclient) ==="
systemctl stop NetworkManager 2>/dev/null || true
pkill dhclient 2>/dev/null || true
pkill dhcpcd 2>/dev/null || true
sleep 1

echo "=== 3) Alza e link (carrier) ==="
ip link set "$IFACE" up
if command -v ethtool >/dev/null 2>&1; then
  echo "ethtool (Link detected / speed):"
  ethtool "$IFACE" 2>/dev/null | egrep "Speed|Duplex|Link detected" || true
else
  echo "(installa ethtool per i dettagli: apt install ethtool - quando avrai rete da USB)"
fi
c=$(cat "/sys/class/net/$IFACE/carrier" 2>/dev/null || echo 0)
if [ "$c" != 1 ]; then
  echo
  echo "PROBLEMA: nessun carrier (link fisico) su $IFACE — il kernel non vede cavo/connessione attiva."
  echo "  - Prova un altro cavo, altra presa, switch/accensione, non solo AP WiFi."
  echo "  - su alcune TV box l'eth è r101 o USB: verifica dmesg:   dmesg | grep -i -E 'eth|usb|gig'"
  echo
  if [ -t 0 ] && [ -t 1 ]; then
    read -r -p "Continuo comunque con il DHCP? [y/N] " a
    if [ "${a:-}" != "y" ] && [ "${a:-}" != "Y" ]; then
      exit 1
    fi
  else
    exit 1
  fi
else
  echo "carrier=1  (cavo/PHY ok)"
fi

echo
echo "=== 4) DHCP sull'interfaccia ==="
if command -v dhclient >/dev/null 2>&1; then
  dhclient -4 -1 -v -pf /run/dhclient."${IFACE}".pid -lf /var/lib/dhcp/dhclient."${IFACE}".leases "$IFACE" 2>&1 || true
elif command -v dhcpcd >/dev/null 2>&1; then
  dhcpcd -4 -L -t 30 "$IFACE" 2>&1 || true
else
  echo "Non trovo dhclient né dhcpcd. Senza pacchetto isc-dhcp-client o dhcpcd non puoi usare il DHCP in automatico."
  echo "Solo: IP manuale (sotto) o installare .deb da USB."
  exit 1
fi

echo
echo "=== 5) indirizzi e rotta predefinita ==="
ip -4 addr show dev "$IFACE"
ip -4 route
echo
if ip -4 -o addr show dev "$IFACE" 2>/dev/null | grep -q .; then
  echo "Hai un IPv4. Prova: ping -c1 1.1.1.1"
  echo "Poi: systemctl start ssh; systemctl start sshd  (nome unit dipende da Debian)"
  exit 0
fi

echo
echo "=== 6) Nessun lease — rete a IP statico o router senza DHCP ==="
echo "Imposta a mano (ESEMPIO: LAN 192.168.1.x, router .1) — adatta a casa tua:"
echo
echo "  ip addr flush dev $IFACE"
echo "  ip addr add 192.168.1.210/24 dev $IFACE"
echo "  ip r add default via 192.168.1.1"
echo "  echo 'nameserver 1.1.1.1' > /etc/resolv.conf"
echo
echo "Poi dal PC (stessa sottorete) pinga 192.168.1.210 e connettiti in SSH se sshd attivo."
exit 1
