# Adapting to Other Dashboards

The project is Solis-first, but the kiosk core is intentionally generic.

You can use it for:

- Home Assistant dashboards
- Grafana dashboards
- inverter portals other than SolisCloud
- local status pages
- off-grid / energy monitoring pages
- any web UI that works well as a Chromium kiosk

## What Is Generic

The generic kiosk layer handles:

- opening an URL remotely via SSH
- restarting Chromium safely
- running under Xorg/Openbox
- hiding the mouse cursor
- setting Chromium window size and zoom
- preserving a runtime URL in `~/.tvbox-kiosk-url`
- enabling automation only when the URL matches a configured prefix

## What Is Profile-Specific

The Solis-specific behavior lives in env configuration:

```bash
config/solis-monitor.env.example
```

The important profile variables are:

```bash
TVBOX_AUTOMATION_URL_PREFIX='https://www.soliscloud.com/'
TVBOX_DOMSTRIP_SELECTORS='...'
TVBOX_SCROLL_TARGET_SELECTOR_X='...'
TVBOX_SCROLL_TARGET_SELECTOR_Y='...'
TVBOX_SCROLL_DX='245'
TVBOX_SCROLL_DY='116'
TVBOX_SCROLL_DELAY_SEC='15'
TVBOX_WINDOW_SIZE='1024,600'
TVBOX_ZOOM_FACTOR='1.25'
```

For another dashboard, create a new env file with a different URL prefix and selectors.

## Minimal Generic Dashboard

For a dashboard that does not need CSS injection or auto-scroll:

```bash
export TVBOX_AUTOMATION_URL_PREFIX='https://homeassistant.local/'
export TVBOX_DOMSTRIP_ENABLE='0'
export TVBOX_SCROLL_ENABLE='0'
export TVBOX_WINDOW_SIZE='1024,600'
export TVBOX_ZOOM_FACTOR='1.0'
```

Then open it:

```bash
./open-page.sh --monitor 'https://homeassistant.local/lovelace/solar'
```

Because automation is disabled, `--monitor` mostly means “normal kiosk page, but persisted in the kiosk flow”.

## Dashboard With CSS Cleanup

For a portal that needs headers/sidebars hidden:

```bash
export TVBOX_AUTOMATION_URL_PREFIX='https://example-dashboard.local/'
export TVBOX_DOMSTRIP_ENABLE='1'
export TVBOX_DOMSTRIP_SELECTORS='header,.sidebar,.top-nav'
export TVBOX_SCROLL_ENABLE='0'
```

You will usually find selectors from Chromium DevTools on a desktop machine first, then copy them into the env file.

## Dashboard With Auto-Scroll

For dashboards where useful content is off-screen:

```bash
export TVBOX_SCROLL_ENABLE='1'
export TVBOX_SCROLL_DELAY_SEC='10'
export TVBOX_SCROLL_INTERVAL_SEC='10'
export TVBOX_SCROLL_DX='0'
export TVBOX_SCROLL_DY='120'
export TVBOX_SCROLL_TARGET_SELECTOR_Y='html, body'
```

Keep values conservative. Many portals use nested scroll containers, so the target selector may need tuning.

## Recommended Future Layout

If multiple dashboards are added, use profile files:

```text
config/profiles/
  solis.env.example
  home-assistant.env.example
  grafana.env.example
config/local/
  solis.local.env
```

The current repo keeps the Solis profile simple because it is the first tested and documented use case.
