# TV box — troubleshooting notes

Quick reference for recurring issues on Debian/tvbox (networking, SSH, mDNS, kiosk). Update it if facts or policies change.

## Network: Wi‑Fi “connected” but no IP / slow DHCP

- **Layer 2 before layer 3:** run `wpa_cli -i wlan0 status` and look for `wpa_state=COMPLETED`. Without association, DHCP won’t work.
- **Common conflict:** `NetworkManager` + `systemd-networkd` + `dhcpcd` on the same `wlan0` → races, timeouts, “no IP”. On kiosk setups: prefer **one stack** (e.g. wpa + `systemd-networkd`, or wpa + `dhclient` from TTY recovery).
- **wpa driver:** on modern chips prefer **`-Dnl80211`**, not **wext**; Avahi is unrelated. Messages mentioning “nl80211” vs wext hint at this.
- **“Twin” interface (e.g. `wpa@wlan1` failed):** systemd units restarting for nothing; consider `systemctl mask` for the unused instance.
- **Persistence:** one-off `wifi-connect.sh` without writing `/etc/wpa_supplicant/` and enabling units won’t survive reboot. Prefer `wpa_supplicant-wlan0.conf` + `wpa_supplicant@<iface>`.
- See `scripts/box-wifi-persist.sh`, `scripts/box-wifi-tty-recovery.sh`, `scripts/box-wifi-diagnose.sh` and the `wlan1` note in `docs/system-info.md`.

## Ethernet 1:1 (Mac ↔ box) vs Wi‑Fi: two subnets

- **Static IP 1:1:** Mac and box must be in the **same /24** (e.g. `192.168.2.20/24` and `192.168.2.10/24`). `192.168.2.x` and `192.168.5.x` **won’t** reach each other at L3 without a router.
- With **Wi‑Fi**, the box often has a different address (e.g. `192.168.5.248`). If you unplug Ethernet, **don’t** keep using the `eth0` IP from another subnet: connect via the **Wi‑Fi IP** or resolve `tvbox.local` from the **same** LAN.
- **Default route:** if `ip route` shows `default` via `wlan0`, that’s the Internet path; `eth0` 1:1 is not the default.
- See `scripts/box-eth-tty-recovery.sh`.

## “I can ping an IP from ifconfig, but not from another host”

- Same **L3 and policy:** Wi‑Fi client isolation, box firewall **INPUT**, client on **different VLAN/subnet**.
- **1:1 vs Wi‑Fi:** the issue is often the wrong subnet/interface, not “broken DHCP”.

## mDNS / `tvbox.local`

- `*.local` = **multicast (mDNS)**. Su Linux serve in genere **Avahi** (`avahi-daemon`), UDP **5353**, hostname (es. `tvbox`) coerente.
- In `/etc/avahi/avahi-daemon.conf` le chiavi (`publish-addresses`, `use-ipv4`) stanno nelle sezioni corrette (`[publish]`, `[server]`), **non** appendate in coda (rischio farle finire sotto `[rlimits]` e il demone **non** parte).
- Se “prima andava, ora no”: spesso **immagine/reset** (nessun pacchetto), **avahi fermo o config errata**, o **il nome** risolveva in altro modo (router, cache Mac). Verificare: `avahi-resolve -4 -n tvbox.local`, `systemctl status avahi-daemon`.

## SSH: password prompt even with the “right key”

- Sul server la chiave deve stare in **`~/.ssh/authorized_keys`** dell’**utente con cui accedi** (stessa `pub` può esistere sia sotto `root` che `admin`).
- **Sul client Mac:** con più chiavi in **agente** o default `id_ed25519` / `id_rsa`, `ssh` prova **tante** chiavi; il server rifiuta e poi compare la **password**. Fix: in `~/.ssh/config` per l’`Host` interessato:
  - `IdentityFile ~/.ssh/tuachiave`
  - **`IdentitiesOnly yes`**
- Senza `config`: `ssh -i ~/.ssh/tuachiave -o IdentitiesOnly=yes user@host`.

## User `admin` and empty `/home`

- After reset/reinstall, **`admin` may not exist** and `/home` may be empty: it’s not “SSH broken for admin”, the user/home are missing. Kiosk files (`.xinitrc`, etc.) under `/home/admin` must be **recreated or restored from backup**.

## Booting from microSD vs eMMC: “nothing works” because it’s a different root

- With a **microSD inserted**, firmware may boot **from SD** instead of the **internal eMMC**: same hardware, **different OS** (different install, kernel cmdline, packages, `root=` device).
- **Typical symptoms:** via SSH the “box” looks right (hostname, IP), but tools/states you expect are **missing** (`startx`, `sudo`, `.xinitrc`, Xorg, users), or errors don’t match the system you configured on eMMC.
- **Quick check:** `cat /proc/cmdline` (look for `root=/dev/mmcblk0p…` vs `mmcblk1p…`), `findmnt /`, `lsblk -o NAME,SIZE,MOUNTPOINTS`. If root is on `mmcblk0` and your “good tvbox” is on `mmcblk1`, you are **booting from SD**.
- **Mitigation:** remove the SD to force eMMC, or align both images only if you truly want dual-boot; when debugging, **always note** which device backs `/`.

## Repo file references

| File / cartella | Contenuto |
|-----------------|-----------|
| `docs/ssh-config.snippet` | Example `~/.ssh/config` entry (admin, `IdentityFile`, `IdentitiesOnly`, host/IP) |
| `scripts/box-wifi-persist.sh` | Persistent Wi‑Fi setup (nl80211, `systemd-networkd`) |
| `scripts/box-wifi-tty-recovery.sh` / `box-eth-tty-recovery.sh` | TTY recovery without network |
| `lib/kiosk/box-kiosk-page.sh` | Runs on the box (Chromium, `-boot` support for `.xinitrc`) |
| `scripts/xorg-tvbox-meson-dri.conf` | Xorg: dual DRM (Meson), avoid framebuffer issues / force `card1` |
| `open-page.sh` → `lib/kiosk/open-page.sh` | Mac-side client; `BOX`, `-boot` |
| `docs/system-info.md` | System snapshot (update after changes) |
| `solis-monitor.sh` → `deploy/solis-monitor/` | `.xinitrc` + Solis URL snapshot; restore to another box; `pull` after tuning |
| `config/solis-monitor.env.example` | Public Solis automation tuning template |
| `docs/USAGE.md` / `docs/INDEX.md` | Quick guide for the two root scripts; docs index |

*Last updated: 2026-04-25 (Solis monitor + housekeeping).*
