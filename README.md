# linux-amlogic-sc2-images

**Debian Linux for the Jio JMSC200A set-top box** (Amlogic SC2 / S905X4), running a **mainline
Linux kernel** natively from the box's internal storage, with a rescue system and stock Android
kept as fallbacks. You install it from a Windows or Linux PC with one installer.

> [!WARNING]
> **Flash at your own risk.** Installing this changes the software on your box's internal storage.
> Although every step is designed to be recoverable, a mistake, a power cut, a different hardware
> revision or an unknown bug can leave the box **unable to start (bricked)**, possibly for good.
>
> - **The author is not responsible** for any damage, bricked device, lost data, lost warranty,
>   lost service or any other loss resulting from using this project. Everything here is provided
>   "as is", **without any warranty** (see [LICENSE](LICENSE), sections 11 and 12).
> - Only use it on a box **you own and can afford to lose**. Do not use it on a rented or leased
>   unit, or on a box you need for your TV/internet service.
> - **These images are for the Jio JMSC200A only.** Do not install them on any other Jio JMS
>   model, even one that looks the same. Other models have different hardware: the device tree
>   can set up their parts wrongly, or Linux fails to start and the box falls through to Android,
>   which then **wipes its user data** (see "Know this" below).
> - Developed and tested on **the author's own JMSC200A units only**. Other units, even of the same
>   model, may have different hardware or firmware.
> - Installing **erases Android's user data** (apps, logins and files in Android).
> - By installing, you accept these risks.

Not affiliated with, endorsed by or supported by Jio, Amlogic, Realtek or the Debian project.
"Debian" is a registered trademark of Software in the Public Interest, Inc.; this is an unofficial,
Debian-based system.

Project author: **Mayank Raut**. Kernel patches:
[themayankraut/linux-amlogic-sc2-patches](https://github.com/themayankraut/linux-amlogic-sc2-patches).

**[0.1.0-beta3.1 pre-release](https://github.com/themayankraut/linux-amlogic-sc2-images/releases/tag/v0.1.0-beta3.1)**
is beta3 with the eMMC tuned for each box (made for the hang at the first start on boxes with a
Samsung BJTD4R eMMC; not yet confirmed on such a box), Wi-Fi and Bluetooth for boxes with the RTL8822CS chip, extra kernel
parameters, and an update for boxes installed with beta3. Beta3 added hardware video decoding,
HDMI audio, 4K/HDR output, FreeSync, a seamless boot logo, a faster CPU and storage, the front LED
and pinhole, and both USB ports as hosts. It is a beta for testers: some features could not be
tested here. The [changelog](CHANGELOG.md) says what was tested on the box and what still needs
testers. It comes as two downloads, a server image and a Desktop image, plus the update for beta3
installations.

## Where do I get Debian?

**Debian 13 (trixie) ARM64 is included in the installer ZIP.** Download both files:

- [Installer ZIP (server)](https://github.com/themayankraut/linux-amlogic-sc2-images/releases/download/v0.1.0-beta3.1/jmsc200a-linux-0.1.0-beta3.1.zip)
- [SHA-256 checksum](https://github.com/themayankraut/linux-amlogic-sc2-images/releases/download/v0.1.0-beta3.1/jmsc200a-linux-0.1.0-beta3.1.zip.sha256)

Or the **Desktop image**, the second download of the same release (a light desktop for the TV,
Firefox, Kodi, mpv; same kernel, installer and rescue system), with its own checksum:

- [Installer ZIP (Desktop)](https://github.com/themayankraut/linux-amlogic-sc2-images/releases/download/v0.1.0-beta3.1/jmsc200a-linux-desktop-0.1.0-beta3.1.zip)
- [SHA-256 checksum](https://github.com/themayankraut/linux-amlogic-sc2-images/releases/download/v0.1.0-beta3.1/jmsc200a-linux-desktop-0.1.0-beta3.1.zip.sha256)

See [docs/DESKTOP.md](docs/DESKTOP.md).

**Already running beta3?** Update it in place with
[`jmsc200a-linux-update-0.1.0-beta3.1.tar.gz`](https://github.com/themayankraut/linux-amlogic-sc2-images/releases/download/v0.1.0-beta3.1/jmsc200a-linux-update-0.1.0-beta3.1.tar.gz)
and its [checksum](https://github.com/themayankraut/linux-amlogic-sc2-images/releases/download/v0.1.0-beta3.1/jmsc200a-linux-update-0.1.0-beta3.1.tar.gz.sha256)
(server and Desktop; the box needs Internet). See
[Beta3 to beta3.1](docs/UPDATES.md#beta3-to-beta31).

**Already running beta2?** Beta2 to beta3.1 is a **fresh installation**: the beta2 update tool
cannot replace the device tree that the bootloader loads, and beta3 needs a new one. Copy your files
off the box, return it to stock Android with your old backup, get root access in Android again
(getting it is up to you), then install beta3.1. See
[Beta2 to beta3](docs/UPDATES.md#beta2-to-beta3). From beta3 on, updates can replace the device
tree too.

GitHub's **Code → Download ZIP** and **Source code** archives contain build sources only.
The [beta3.1 source tag](https://github.com/themayankraut/linux-amlogic-sc2-images/tree/v0.1.0-beta3.1)
`v0.1.0-beta3.1` matches the installer source, the update bundle and the guides bundled in both
ZIPs, server and Desktop.

The installer takes the Debian system from `images/rescue.img` and unpacks it onto
internal storage. The ZIP also contains the kernel, modules, device tree and rescue system.
You don't need a Debian ISO, a separate root filesystem download or a flashing tool.
**Do not flash `rescue.img` directly.** It is not a whole-device image.

## Quick start

1. Check that you have what's needed (next section).
2. [Verify the release ZIP](docs/INSTALL.md#step-1-download) against its `.zip.sha256`
   file and unpack the whole ZIP into a short path, e.g. `C:\jmsc200a`.
3. On the box, in Android: *Settings > Device Preferences > About*, tap *Build* 7 times, then
   *Developer options > USB debugging* on. Connect the box's **black** USB port to the PC with a
   USB A-to-A cable, and the box to your router with an Ethernet cable.
4. **Windows:** double-click `install.bat`. **Linux:** run `./install.sh`.
5. Choose **1) Install Linux** and follow the instructions. The installer checks everything first,
   makes and verifies a backup of the box on your PC (about 4 GB, 5-15 minutes; **excludes
   Android user data**) and asks for your user name and password. Then the box restarts and
   installs Linux by itself: up to about 25 minutes, of which about 15 minutes (Desktop image; about
   5 for the server image) with **only the boot logo on the TV**. Don't unplug it then. The installer
   prints what it sees every minute and waits until Linux has started.
6. Log in: `ssh <your user>@jmsc200a.local`, or with a USB keyboard on the TV. The Desktop image
   logs in on the TV by itself.

See [docs/INSTALL.md](docs/INSTALL.md) for the full guide.

## What you need

- A **Jio JMSC200A** that is **already unlocked and rooted**: adb as root, `rootshell2.jar` (in
  the installer folder or already on the box in `/data/local/tmp/`), or Magisk `su`.
  `rootshell2.jar` is not included. The installer finds the method by itself
  ([Root access](docs/INSTALL.md#root-access)). This project does not cover unlocking or rooting.
  The installer refuses other models and locked boxes.
- Android must report a valid active slot (`_a` or `_b`) matching the boot settings.
  Only the `_b`-active layout has been tested on hardware.
- A **Windows 10/11 or Linux PC** with about 10 GB free disk space. Windows offers to download
  `adb` from Google if missing. On Linux, install `adb` first (`sudo apt install adb` on Debian/Ubuntu).
- A **USB A-to-A cable** for the box's black port (a data-only cable without the 5 V wire is
  safest, see [docs/USB.md](docs/USB.md#cable-and-power)), or the box on your network with
  network debugging on.
- An **Ethernet** connection for the box (Wi-Fi works after installation, see below).
- 30-60 minutes, and the box's own power adapter. Don't unplug the box during installation.

## What works

State in beta3.1. "Tested" means tested on the author's box. "Simulated" means the box was checked
with a made-up TV or receiver description, not a real one. "Pending" means not yet tested on the
box: treat it as unknown.

| Area | State | Notes |
|---|---|---|
| Boot | yes | Native from eMMC. Automatic fallback: second kernel, rescue system, then Android |
| CPU | yes | 4x Cortex-A55, 13 steps from 100 MHz to 2.0 GHz incl. 1.2/1.4 GHz, cluster bus scaling with the CPU, speed-bin voltages (tested). Optional 2.1 GHz boost, off by default: [docs/INSTALL.md](docs/INSTALL.md#optional-21-ghz-cpu-boost) (tested) |
| eMMC | yes | HS400 tuned for each box at every start, HS200 if the tuning or its check fails; about 150-194 MB/s read depending on the test (tested on two eMMC models; Samsung BJTD4R needs testers) |
| Ethernet | yes | 100 Mbit/s (tested) |
| Wi-Fi | yes* | RTL8822ES, 5 GHz 2x2, measured ~360 Mbit/s send / ~290 Mbit/s receive (tested). Boxes with an RTL8822CS: Wi-Fi works (tested by a user) |
| Bluetooth | yes* | RTL8822ES over UART (tested); RTL8822CS (tested by a user). LDAC/aptX/aptX HD/LC3 audio codecs on the Desktop image: needs testers |
| USB | yes | Blue port: USB 3, host only (USB 2 stick tested; USB 3 speed needs testers). Black (OTG) port: host by default (tested, USB 2), or a USB network link to a PC with `jmsc200a-usb-mode` (tested). See [docs/USB.md](docs/USB.md) |
| HDMI | yes | Up to 1080p144 on monitors (tested); a monitor that shows another input at start-up is picked up when you switch to the box (tested); 4K and 4096x2160 up to 60 Hz, YUV 4:2:0 (simulated; needs testers with a 4K TV) |
| HDR | yes | HDR10, HLG, 10-bit colour (simulated; needs testers with an HDR TV) |
| VRR | yes | FreeSync, low framerate compensation (timing tested; needs testers with a FreeSync monitor) |
| HDMI audio | yes | PCM 32-96 kHz (tested). Dolby/DTS passthrough incl. TrueHD/DTS-HD MA (simulated; needs testers with an AV receiver) |
| GPU | yes | Mali-G31 with panfrost (OpenGL ES 3.1), up to 846 MHz, Mesa 26 from Debian backports (tested on two boxes); the Desktop image has Mesa 26.1.6 with the upstream fix for GPU errors when a GPU program closes (tested) |
| Hardware video decoding | yes | H.264, HEVC (8/10-bit), VP9, AV1, MPEG-2, MJPEG (tested); video straight to the screen: 4K30 H.264 at 29.97 fps and 4K60 HEVC at 59.9 fps with no dropped frames in our test player (tested). Kodi, mpv and Firefox on the Desktop image: Kodi and mpv tested (H.264 and HEVC in hardware, 4K60 HEVC included); Firefox H.264 in hardware tested with an earlier build, YouTube not re-tested for this build. In beta3 the Desktop image decodes VP9 and AV1 in software (hardware in beta4; YouTube in Firefox: H.264 up to 1080p in hardware). MPEG-4 Part 2 (DivX/Xvid) on the CPU |
| Front LED, reset pinhole | yes | LEDs, LED states and pinhole key tested; 5 s pinhole rescue restart tested with a simulated button press |
| Crypto engine, 2D accelerator (GE2D) | yes | tested |
| Thermal | yes | CPU throttling from 85 °C |
| Boot logo | yes | seamless: the screen stays on from the logo to the console with no visible blackout and no signal loss, no flash (tested) |
| HDMI CEC, IR remote | no | planned for beta4 |
| Suspend / resume, deep idle | no | planned for beta4 |
| Hardware video encoding, deinterlacer | no | planned for beta4 |

\* The RTL8822ES's Wi-Fi/Bluetooth firmware isn't in linux-firmware yet and isn't included here.
The installer copies it from **your own box's Android** during installation; it never leaves your
unit. Boxes with an RTL8822CS use Debian's `firmware-realtek`, which is in the images. The video decoder's firmware is also copied from your box. See [docs/FIRMWARE.md](docs/FIRMWARE.md).

**Good for:** home server, NAS, Docker, Pi-hole/AdGuard Home, Home Assistant, SSH box, light
desktop, local media playback (testers wanted).
**Not good for:** Netflix, Prime Video, Disney+ and other DRM streaming in HD/4K (no Widevine L1;
Widevine L3 in Brave only, usually up to 720p), Dolby Vision, Atmos decoding on the box (Atmos
only by passthrough to a receiver).

## How it protects your box

```
power on
  ├─ Linux with the current kernel        (tried twice)
  ├─ Linux with the fallback kernel        (third try)
  ├─ rescue system on the cache partition  (fourth try)
  └─ stock Android                         (last resort, see below)
```

- **Nothing that starts the box is ever written:** bootloader, TEE, factory and calibration data
  stay untouched. Installation uses the inactive boot partition, `cache`, `userdata` and
  the boot settings (`env`). The active Android boot partition, `super` and `vbmeta` stay intact.
- **Verified backup first:** without a complete backup on your PC, checked file by file, the
  installer does not write anything.
- **Your box's own settings:** the boot chain is added to your unit's own `env`, keeping its unlock
  state; both copies are written, read back and compared before the box restarts.
- **Kernel and device tree updates are tried first.** Leave the box powered on for at least two minutes
  after each start. An earlier restart counts as a failed attempt.
- **Snapshots:** the system lives on btrfs; a snapshot is taken before every `apt` run and daily,
  and you can roll back from Linux or the rescue system without touching `/home`.
- **Back to stock:** the installer's *Return to stock Android* option writes your backup back and
  lets Android do a factory reset.

**Know this:** if Linux, the fallback kernel *and* the rescue system all fail, Android starts. Android
finds Linux's file system in its user-data space and formats it like a factory reset: the box works
again (as Android), but **Linux and your files in `/home` are lost**. Keep copies of important files.

## Documentation

| | |
|---|---|
| [docs/INSTALL.md](docs/INSTALL.md) | step-by-step installation |
| [docs/RECOVERY.md](docs/RECOVERY.md) | when something goes wrong, and returning to stock Android |
| [docs/UPDATES.md](docs/UPDATES.md) | system and kernel updates, snapshots, rollback |
| [docs/FIRMWARE.md](docs/FIRMWARE.md) | Wi-Fi / Bluetooth and video decoder firmware |
| [docs/USB.md](docs/USB.md) | the two USB ports, USB network link to a PC, cable warning |
| [docs/DESKTOP.md](docs/DESKTOP.md) | the Desktop image (second download) |
| [docs/DESIGN.md](docs/DESIGN.md) | partition layout and boot chain in detail |
| [docs/BUILDING.md](docs/BUILDING.md) | building the release yourself |
| [CHANGELOG.md](CHANGELOG.md) | releases and test log |

## Repository layout

| Path | What |
|---|---|
| `installer/` | the PC installer (`install.bat`/`install.ps1` for Windows, `install.sh`) and the scripts it runs on the box in Android (`box/`) |
| `rootfs/` | scripts and systemd units installed into Linux and the rescue system (snapshots, rollback, kernel updates, stage 2, restore) |
| `tools/` | `jmsc200a-env` (boot settings), `jmsc200a-fw` (firmware extraction), `jmsc200a-subvol` (btrfs), the initramfs, and the env reference implementation |
| `build/` | building the release zip from a kernel build (see [docs/BUILDING.md](docs/BUILDING.md)) |
| `docs/` | user and design documentation |

The release builder takes a separately built kernel and uses `debootstrap` to assemble
Debian from packages at build time. End users install the resulting ZIP.

## FAQ

**Why only Debian? What about Armbian, CoreELEC, LibreELEC?**
Debian works today with this kernel. Armbian support would be contributed to Armbian's own build
system as a community board rather than published here under their name. CoreELEC is built on
Amlogic's vendor kernel, not mainline. LibreELEC (mainline) needs hardware video decoding, which
beta3 brings for this box; LibreELEC support is not planned here.

**Is this in mainline Linux?**
Not yet. Many of the kernel changes for this box have been sent to the Linux kernel mailing lists and are
under review; maintainers have acked some of them. None are merged yet, so the kernel comes from
this project.

**Does it work on other Jio boxes (JMS models)?**
No. Only the JMSC200A. See the warning at the top.

**Which boot slot does Linux use?**
The installer chooses the opposite partition automatically. If Android is running from
`_a`, Linux uses `boot_b`; if Android uses `_b`, Linux uses `boot_a`. Don't switch slots
manually. If the check reports conflicting slots, stop. If the backup no longer matches
your box's boot images, keep it and make a fresh backup before installing.

**Can I just flash files with fastboot?**
No. The boot settings (`env`) are different on every unit and hold its unlock state; they must be
changed in place on the box, with read-back verification. That's what the installer does.

## Sources and credits

- Project author: **Mayank Raut**
  ([themayankraut/linux-amlogic-sc2-patches](https://github.com/themayankraut/linux-amlogic-sc2-patches)).
- Kernel: [themayankraut/linux-amlogic-sc2](https://github.com/themayankraut/linux-amlogic-sc2),
  branch `sc2-v7.3.9` (mainline Linux 7.3.9 + the SC2/JMSC200A series); patch series and changelog:
  [themayankraut/linux-amlogic-sc2-patches](https://github.com/themayankraut/linux-amlogic-sc2-patches).
  Each release names the exact kernel commit it was built from.
- The kernel builds on the work of the upstream Linux and Amlogic communities (BayLibre, Amlogic,
  the linux-amlogic maintainers) and on Realtek's GPL drivers; see the patches repository for the
  full credits.
- Root filesystem: Debian packages from the Debian project, under their own licences. The
  initramfs contains BusyBox from Debian's `busybox-static` package (GPL-2.0).

## Tool use

This project is developed with an AI coding assistant, Claude Opus (Anthropic). It
does much of the hands-on work: building, testing on the hardware, and drafting code and
documentation. I direct the work, review every change and publish it, and I take responsibility for
it.

## Licence

Scripts, tools and documentation in this repository: GPL-2.0 (see LICENSE). The release images
contain the Linux kernel (GPL-2.0) and Debian packages under their own licences; the kernel source
is published in the repositories above.
