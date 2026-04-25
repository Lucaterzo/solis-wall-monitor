# Daily usage (two scripts)

Prerequisite: in `~/.ssh/config` you have a host like **`box`** that reaches your TV box (see `docs/ssh-config.snippet`).

## 1. Change the page shown on the display

From the repo root:

```bash
./open-page.sh "https://example.com/path"
```

- **One-shot:** restarts Chromium with that URL (writes `~/.tvbox-kiosk-url` in the kiosk session home, usually **admin**).
- **Persist across reboot:** add `-boot` (or `--save`):

```bash
./open-page.sh -boot "https://example.com"
```

Useful vars: `BOX=otherhost`, `KIOSK_HOME=/home/admin`. Details and **zsh** URLs with `?`: see comments in `lib/kiosk/open-page.sh`.

### SolisCloud login vs monitor mode

To do an interactive login, run:

```bash
./open-page.sh --login "https://www.soliscloud.com/"
```

This sets kiosk mode to **login** (helpers disabled). After login, switch to monitor mode:

```bash
./open-page.sh --monitor "<your_station_url>"
```

Automation is site-scoped. Even in `monitor` mode, helpers only run for URLs matching `TVBOX_AUTOMATION_URL_PREFIX` (default: `https://www.soliscloud.com/`). Other pages open normally.

## Configure Solis tuning

Public defaults live in:

```bash
config/solis-monitor.env.example
```

For your own station URL and tuning, copy it to:

```bash
config/solis-monitor.local.env
```

`*.local.env` is ignored by git. `./solis-monitor.sh restore` installs that file as `/home/admin/.tvbox-solis-monitor.env` on the box, and `.xinitrc` sources it at session startup.

## 2. Restore / clone the Solis monitor setup

On another identical TV box (or after a reinstall), with **root SSH** to the device:

```bash
./solis-monitor.sh restore --restart-x
```

- Without `--restart-x`, already-running processes may not see new `.xinitrc` exports; see the script output.
- To **save** `.xinitrc` and the URL back into the repo after manual tuning on the box:

```bash
./solis-monitor.sh pull
```

Deployment details: `deploy/solis-monitor/README.md`.

## More docs

- Amlogic image, microSD boot, Wi‑Fi bootstrap, eMMC install: `docs/AMLOGIC_SETUP.md`
- Hardware build, photos/STL layout: `docs/HARDWARE.md`
- Adapting to other dashboards: `docs/ADAPTING.md`
- Hardware / OS snapshot: `docs/system-info.md`
- Networking, SSH, kiosk troubleshooting: `docs/troubleshooting.md`
