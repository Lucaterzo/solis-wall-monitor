# TV box — system snapshot

Collected via `ssh box` (2026-04-24). Hardware originally an “Android TV box”; now running **Debian 12 (bookworm)** on ARM64 with a custom **meson64** kernel.

## Access

- **Local SSH host alias:** `box` (configure in `~/.ssh/config` or equivalent)
- **Remote hostname:** `tvbox`
- The device MOTD mentions **default root credentials**; you should disable/change them and use SSH keys.

## Hardware platform

| Item | Value |
|------|--------|
| Device tree / model | `Amlogic Meson S4 S905W2 AP201 Reference Board` |
| SoC | Amlogic S905W2 (Meson S4) |
| CPU | ARM **Cortex-A35**, 4 core, AArch64 |
| RAM | ~**2 GiB** (`free` output consistent with 1.9–2 GiB) |
| Internal eMMC storage | `mmcblk1` ≈ 14.7 GiB (root **ext4** + `/boot` **vfat**) |
| Wi‑Fi | `wlan0` (up), `wlan1` (down; see *Systemd*) |
| Ethernet | `eth0` (no carrier at capture time) |

## OS and kernel

- **OS:** Debian GNU/Linux **12 (bookworm)**
- **Arch:** `aarch64`
- **Kernel:** `Linux tvbox 6.12.18-meson64 #82 SMP PREEMPT` (build string: Mar 7 2025)
- **Kernel package:** `linux-image-6.12.18-meson64` (version `20250307`)
- **Init:** `systemd` (state: **degraded** — see below)
- **Installed dpkg packages (order of magnitude):** ~541 (after cleanup 2026-04-24)

## Partitions and mounts (at capture time)

| Device | Type | Mount | FS | Notes |
|--------|------|-------|-----|------|
| `mmcblk1` | disk | | | Main device (`mmcblk0` is usually the external microSD, if present) |
| `mmcblk1p1` | part | `/boot` | vfat | UUID `3170-EDB9` |
| `mmcblk1p2` | part | `/` | ext4 | UUID `6d82d889-8e84-4725-8362-72d3d3c00ef3` |
| `mmcblk1boot0/1` | raw | | | eMMC boot areas |
| | | | | **Swap:** 0 B configured at capture time |

Disk usage on `/` (root): as of 2026-04-24, **~11 GiB free** on ~14 GiB (used **≈ 17%**; before cleanup **≈ 20%** and ~2.5 GiB used).

## Removed stack (cleanup, 2026-04-24)

Removed with `apt purge` + `autoremove` on the **tvbox** (via `ssh box`):

- **MariaDB 10.11** (server, client, libs) — `mariadb` service stopped; no longer running.
- **PHP 8.2** (FPM, CLI, mysql/opcache/readline modules) and related meta-packages.
- **Unused dependencies** removed: e.g. `galera-4`, `socat`, Perl stack for Galera, etc.

No `nginx`/`apache2` packages tied to PHP were present at the time of removal. Some orphaned directories under `/etc/mysql` or `/etc/php/...` may remain if not empty (dpkg warnings); you can remove them manually if needed.

**External microSD:** if only `mmcblk1` is visible, the external microSD usually shows up as **`/dev/mmcblk0`** (or another `mmcblk*`). Verify with `lsblk` / `dmesg` after inserting.

## Network (snapshot)

- **IPv4 on `wlan0`:** `192.168.5.248/24`
- `wlan1`: secondary interface (MAC close to the first), typical AP/second STA — not used at that moment
- Classic interface names forced via kernel cmdline `net.ifnames=0` (hence `eth0`, `wlan0`)

## Kernel command line (summary)

`root=/dev/mmcblk1p2` `rootfstype=ext4` `rootwait` `rw` `console=tty0` `net.ifnames=0` + opzioni sicurezza/hardening (`init_on_alloc`, `randomize_kstack_offset`, kfence, ecc.).

## Graphics and display server

- **DRM:** `card0` = **Mali** (`panfrost` driver, compatible `amlogic,meson-g12a-mali` + `arm,mali-bifrost`); `card1` = **display SoC** (`meson-drm` / `amlogic,meson-s4-vpu`, connectors `HDMI-A-1` and `Composite-1` in sysfs)
- DRI drivers in Mesa include `panfrost_dri.so`, `meson_dri.so`, etc.
- **X11:** `Xorg`, `startx` installed; X drivers: `fbdev`, `evdev` (no “amlogic” entry found in a quick grep)
- **Window manager:** `openbox` installed
- **Display manager:** no `display-manager@` unit active at capture time (manual start of X/Wayland likely)

## Systemd / known issues

- State: **degraded**
- Failed unit: `wpa_supplicant@wlan1.service` — fails if `wlan1` is not the Wi‑Fi interface in use; often disabled/masked or fixed

## APT repositories

- Debian **bookworm** (main, contrib, **non-free**, **non-free-firmware**)
- **security**, **updates**, **backports** enabled
- mirror: `http://deb.debian.org/debian` …

## Capture user

- Access: user UID **1000** (`admin`), groups: `sudo`, `video`, `lpadmin`, … (not necessarily root)

## Notes / useful commands

- **Remove packages:** `apt list --installed`, `apt autoremove`, check dependencies before `purge`
- **MicroSD:** after inserting, use `dmesg -w` / `lsblk` / `blkid`; mount via `udisksctl` or `mount` + `fstab` if permanent; **umount** before removing
- **Xorg/Wayland:** try `startx` from console or a service; logs: `/var/log/Xorg.0.log`, `journalctl -b`; GPU: Panfrost + HDMI via `meson-drm` — if issues, capture `dmesg` and `xrandr`
- **Solis kiosk (known-good setup, replicate to another box):** `deploy/solis-monitor/README.md`, `./solis-monitor.sh restore`; page switching: `./open-page.sh` (see `docs/USAGE.md`)

---

*This file is a snapshot for this project; update it after changes to kernel, network, or storage.*
