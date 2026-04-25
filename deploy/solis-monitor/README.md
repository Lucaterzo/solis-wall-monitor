# Solis monitor — restore to an identical TV box

## What’s in this folder

- **`admin.xinitrc`** — X session for `admin`: `xrandr`, sources `/home/admin/.tvbox-solis-monitor.env`, `exec tvbox-kiosk-loop.sh`.
- **`admin.tvbox-kiosk-url`** — kiosk URL (first line; matches `~/.tvbox-kiosk-url` on the box).
- **`solis-monitor.sh`** — logic: `restore` (push to the box), `pull` (update snapshots from a tuned box).
- **`../../config/solis-monitor.env.example`** — public template for Solis-specific automation tuning.
- **`../../config/solis-monitor.local.env`** — optional private ignored config for your station URL and local tuning.

From the repo root: `./solis-monitor.sh restore` (this folder lives under `deploy/solis-monitor/`).

## New TV box (same hardware / same use)

1. SSH and an **admin** user running `startx` (see `docs/system-info.md`; script `scripts/box-tty1-autologin-startx.sh` can help).
2. Dependencies on the box: **Chromium**, **Python 3** + **`websockets`** (for `tvbox-kiosk-domstrip.py`), plus tools used by `.xinitrc` (`xrandr`, `xset`, …).
3. Adjust `config/solis-monitor.local.env` (ignored by git) if you want to keep your station URL and tuning private.
4. From this repo, with **root SSH** to the box (for `/usr/local/bin` and `chown` on `/home/admin`):

   ```bash
   ./solis-monitor.sh restore --restart-x
   ```

   `--restart-x` is recommended after the first deploy so processes actually pick up `.xinitrc` exports. Alternatively: reboot.

5. Later, to **change only the page**: from the repo root run `./open-page.sh "https://…"` (see `docs/USAGE.md`).

Automation is intentionally Solis-scoped: helpers run only for URLs matching `TVBOX_AUTOMATION_URL_PREFIX`.

## After manual changes on the box

If you edited `.xinitrc` or the URL and want to **save** that state in the repo:

```bash
./solis-monitor.sh pull
```

Then commit `deploy/solis-monitor/admin.*`.

## Archived experiments

The experimental Chromium extension `solis-dom-stripper` is stored in `archive/tvbox-solis-dom-stripper-extension-2026-04-25.zip` (not used in production; we use `tvbox-kiosk-domstrip.py` via CDP).
