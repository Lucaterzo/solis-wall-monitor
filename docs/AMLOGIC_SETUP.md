# Amlogic TV Box Setup

This page documents the first-boot path used for the tested Amlogic A95X-class box.

The currently tested box is already installed to internal eMMC:

```text
OS: Debian GNU/Linux 12 (bookworm)
Root filesystem: /dev/mmcblk1p2 ext4
Kernel family: meson64
```

## 1. Download a Debian image

The image family used for this project comes from:

```text
https://github.com/devmfc/debian-on-amlogic
```

That project provides minimal Debian/Ubuntu images for Amlogic Android TV boxes with a mainline Linux kernel.

Pick an image that matches your box family. For this build the relevant hardware is:

- Amlogic A95X-class TV box
- S905W2 / Meson S4 family
- Debian 12 / bookworm ARM64 image

The exact image filename may change over time, so check the project releases and notes before flashing.

## 2. Flash the image to microSD

Use your preferred image flasher:

- Raspberry Pi Imager
- balenaEtcher
- GNOME Disks
- `dd` (advanced users)

Generic `dd` shape:

```bash
sudo dd if=<image-file>.img of=/dev/<your-microsd-device> bs=4M status=progress conv=fsync
```

Be very careful with the target device: choosing the wrong `/dev/...` can overwrite your computer disk.

## 3. Boot the TV box from microSD

1. Power off the TV box.
2. Insert the flashed microSD.
3. Connect HDMI and keyboard.
4. Power on the TV box.

On compatible boxes, the vendor bootloader should boot the Linux image from microSD. If it still boots Android/eMMC, check the image project instructions for your device-specific boot method.

## 4. First login

The tested image shows a login banner with default root credentials:

```text
root / tvbox
```

Change default credentials as soon as possible if the device will remain reachable on your network.

## 5. Connect Wi‑Fi from the image

Fresh images may include a helper script:

```bash
/root/wifi-connect.sh
```

Use it from the box console to join Wi‑Fi. The current eMMC installation no longer has that first-boot helper, so treat this as a fresh-image bootstrap step.

After networking works, configure SSH from your computer using an alias like:

```sshconfig
Host box
  HostName <box-ip-or-hostname>
  User admin
```

See `docs/ssh-config.snippet` for a fuller example.

## 6. Install to eMMC

Running from microSD is useful for testing, but eMMC is recommended:

- faster boot
- fewer SD-card reliability issues
- cleaner appliance-style setup

Fresh images may include:

```bash
/root/aml-install-to-emmc.sh
```

Run it from the TV box to copy the system from microSD to internal eMMC.

Important:

- Back up anything important first.
- The script writes to internal storage.
- Device naming can differ by boot source. On this tested box, internal eMMC appears as `mmcblk1`; with microSD inserted, SD often appears as `mmcblk0`.

After installation:

1. Power off.
2. Remove the microSD.
3. Boot again.
4. Verify root is on eMMC:

```bash
findmnt /
cat /proc/cmdline
```

## 7. Install the Solis wall monitor files

Once Debian is running from eMMC and SSH works:

```bash
./solis-monitor.sh restore --restart-x
```

Then follow `docs/USAGE.md` for the SolisCloud login / monitor workflow.
