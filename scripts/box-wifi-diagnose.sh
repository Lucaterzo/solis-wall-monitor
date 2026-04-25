#!/usr/bin/env bash
# Diagnosi WiFi (da eseguire SULLA tvbox, root o utente; alcuni comandi vogliono sudo).
# Attaccare l'output a un messaggio o ticket se serve supporto.
set -u

echo "=== $(date -Is)  $(uname -a)"
echo
echo "=== rfkill ==="
command -v rfkill >/dev/null 2>&1 && rfkill list all || true
echo
echo "=== link wireless ==="
ip -br link
echo
echo "=== iw dev (se presente) ==="
command -v iw >/dev/null 2>&1 && sudo iw dev 2>/dev/null || iw dev 2>/dev/null || true
echo
echo "=== systemd: wpa, network, dhcp, NM ==="
for u in wpa_supplicant@wlan0.service wpa_supplicant@wlan1.service systemd-networkd.service \
         dhcpcd.service NetworkManager.service; do
  if systemctl list-unit-files "$u" 2>/dev/null | grep -q .; then
    echo "--- $u ---"
    systemctl is-active "$u" 2>/dev/null || true
  fi
done
echo
echo "=== wpa: ultimi 80 log di boot (senza PSK) ==="
journalctl -b -u 'wpa_supplicant@*' -n 80 --no-pager 2>/dev/null || true
echo
echo "=== networkd: wlan* ==="
command -v networkctl >/dev/null 2>&1 && (sudo networkctl status wlan0 2>/dev/null; sudo networkctl status wlan1 2>/dev/null) || true
echo
echo "=== indirizzi ==="
ip -4 addr show
echo
echo "=== resolv (prime righe) ==="
head -5 /etc/resolv.conf 2>/dev/null || true
echo
echo "=== file wpa in /etc (nomi) ==="
ls -la /etc/wpa_supplicant/ 2>/dev/null || true
echo
echo "=== se esiste wpa per wlan0, solo righe (senza psk) ==="
if [ -f /etc/wpa_supplicant/wpa_supplicant-wlan0.conf ]; then
  grep -vE '^\s*#|^\s*psk=' /etc/wpa_supplicant/wpa_supplicant-wlan0.conf || true
else
  echo "(nessun wpa_supplicant-wlan0.conf)"
fi
echo
echo "=== unit template wpa (ExecStart) ==="
systemctl cat wpa_supplicant@.service 2>/dev/null | head -40 || true
