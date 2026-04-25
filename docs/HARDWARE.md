# Hardware Build

This project was built around a cheap Amlogic TV box and a small HDMI display, turning them into a dedicated SolisCloud wall monitor.

## Tested Setup

- **TV box:** Amlogic A95X-class box
- **SoC family:** Amlogic S905W2 / Meson S4
- **OS:** Debian 12 ARM64, Xorg + Openbox + Chromium
- **Display:** KD070V02 7" HDMI display
- **Resolution:** 1024x600
- **Touch:** available via USB on the display board, but not used by this project

The current software workflow assumes mouse+keyboard are temporarily connected for manual SolisCloud login.

## Display Notes

The KD070V02 panel is small enough that SolisCloud’s standard web UI is not usable as-is. The project uses a Solis profile to:

- hide header/sidebar UI
- set Chromium sizing and zoom
- scroll the Solis dashboard into the useful area
- preserve a display-only, read-only wall monitor experience after manual login

## Photos

Recommended layout for build photos:

```text
hardware/photos/
  front.jpg
  wiring.jpg
  back.jpg
```

Suggested shots:

- finished monitor next to the A95X box
- back side wiring: HDMI, USB power/touch, DC input
- inside enclosure / printed parts
- final wall/table placement

## 3D Printed Parts

Recommended layout for printable files:

```text
hardware/stl/
  display-frame.stl
  tvbox-mount.stl
  stand-or-wall-mount.stl
```

Keep STL files separate from software docs so the repo remains easy to browse. If you publish multiple revisions, prefer:

```text
hardware/stl/v1/
hardware/stl/v2/
```

## Power and Cabling

The exact power setup depends on the display board and TV box model. The photographed build uses:

- HDMI from the TV box to the display controller
- USB from the TV box to the display board (touch is not used by the software)
- separate display power input if required by the controller board

Document your power supply ratings before publishing, especially if others may reproduce the build.
