# solis-wall-monitor

A DIY SolisCloud wall monitor using a cheap Amlogic TV box, Debian, Chromium kiosk mode, and a 7" HDMI display.

The project is Solis-first for people who want a small dedicated solar / battery / off-grid monitor, but the kiosk core is generic: it can be adapted to Home Assistant, Grafana, local dashboards, or other inverter portals by changing a profile env file.

## What It Looks Like

This project is intended to include:

- photos of the finished hardware build
- photos of the Amlogic A95X + KD070V02 wiring
- STL files for a 3D printed enclosure / stand

Suggested repo layout for those assets:

```text
hardware/
  photos/
  stl/
```

Current tested hardware:

- **TV box:** Amlogic A95X-class box, S905W2 / Meson S4, Debian 12 ARM64
- **Display:** KD070V02 7" HDMI display, 1024x600
- **Touch:** the panel includes USB touch, but this project currently does **not** use touch input

## How It Works

This repo is designed for **manual-first** SolisCloud setups:

- Connect mouse+keyboard to the box and do an interactive SolisCloud login.
- After login, switch to **monitor mode**. The kiosk reuses the existing browser session.
- Automation is **Solis-scoped**: CSS injection, header/sidebar stripping and auto-scroll only run for URLs matching `TVBOX_AUTOMATION_URL_PREFIX`.
- If the box has been powered off for ~24–48h, you may need to repeat the login step.

## Quick start

If your TV box is still running Android or booting from a fresh microSD image, start here:

```text
docs/AMLOGIC_SETUP.md
```

Short version:

1. Download a Debian image for Amlogic TV boxes from `devmfc/debian-on-amlogic`.
2. Flash it to a microSD card.
3. Boot the Amlogic box from microSD.
4. Use the image helper `/root/wifi-connect.sh` to join Wi‑Fi, if present.
5. Install to internal eMMC with `/root/aml-install-to-emmc.sh`, if present.
6. Remove the microSD, boot from eMMC, then run this project’s restore step.

After Debian and SSH are working:

```bash
./solis-monitor.sh restore --restart-x
```

Then use the Solis workflow:

1) **Open SolisCloud and login (automation disabled):**

```bash
./open-page.sh --login "https://www.soliscloud.com/"
```

2) **After you are logged in, open your station URL (automation enabled):**

```bash
./open-page.sh --monitor "<your_station_url>"
```

If you use `./open-page.sh` for any non-Solis page, the page opens normally and the automation helpers stay off.

3) Optional: **make it persistent across reboots** (writes `.xinitrc` on the box):

```bash
./open-page.sh --monitor -boot "<your_station_url>"
```

## Commands (from this directory)

| Script | What it does |
|--------|---------|
| **`./open-page.sh`** | From your Mac: open a URL on the TV box (SSH to `box`). Supports `--login` / `--monitor`; helpers only run for configured Solis URLs. Use `-boot` to persist across reboots. |
| **`./solis-monitor.sh`** | Restore a known-good configuration snapshot to a new box (installs scripts into `/usr/local/bin`, updates `.xinitrc`, installs the env config, initializes the kiosk mode file). |

Step-by-step guide: **`docs/USAGE.md`**. Amlogic setup: **`docs/AMLOGIC_SETUP.md`**. Hardware build notes: **`docs/HARDWARE.md`**. Adaptation guide: **`docs/ADAPTING.md`**. Docs index: **`docs/INDEX.md`**.

## Configuration Profiles

Solis tuning lives in env files:

- `config/solis-monitor.env.example` — public template
- `config/solis-monitor.local.env` — private local file, ignored by git

That env controls:

- station URL
- automation URL prefix
- display mode / window size
- zoom factor
- DOM selectors to hide
- scroll target, delay, interval, and X/Y offsets

See `docs/ADAPTING.md` for how to reuse the kiosk core with other dashboards.

## Layout

| Folder | Contents |
|----------|-----------|
| **`hardware/`** | Suggested location for photos and STL files (`hardware/photos/`, `hardware/stl/`). |
| **`lib/kiosk/`** | Scripts that run on the box (`box-kiosk-page.sh`, loop, domstrip, state, relay) and the Mac-side SSH helper (`open-page.sh`). |
| **`deploy/solis-monitor/`** | Snapshot `admin.xinitrc` / `admin.tvbox-kiosk-url` + `restore` / `pull` logic. |
| **`config/`** | Public env template (`solis-monitor.env.example`) and optional private ignored env (`solis-monitor.local.env`) for station URL and tuning. |
| **`docs/`** | System snapshot (`system-info.md`), troubleshooting notes, SSH config snippet. |
| **`scripts/`** | System utilities (Wi‑Fi, Ethernet, TTY, Xorg) to run on the box or keep as reference. |
| **`archive/`** | Zip archives of experiments / retired attempts. |
