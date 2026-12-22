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
> - Developed and tested on **the author's own JMSC200A units only**. Other units, even of the same
>   model, may have different hardware or firmware.
> - Installing **erases Android's user data** (apps, logins and files in Android).
> - By installing, you accept these risks.

Not affiliated with, endorsed by or supported by Jio, Amlogic, Realtek or the Debian project.
"Debian" is a registered trademark of Software in the Public Interest, Inc.; this is an unofficial,
Debian-based system.

**[0.1.0-beta2 pre-release](https://github.com/themayankraut/linux-amlogic-sc2-images/releases/tag/v0.1.0-beta2)** adds kernel support for Docker networking and fixes Wi-Fi startup on boxes without Wake-on-WLAN firmware.
See the [test log](CHANGELOG.md#test-log) for hardware coverage and outstanding checks.

## Where do I get Debian?

**Debian 13 (trixie) ARM64 is included in the installer ZIP.** Download both files:

- [Installer ZIP](https://github.com/themayankraut/linux-amlogic-sc2-images/releases/download/v0.1.0-beta2/jmsc200a-linux-0.1.0-beta2.zip)
- [SHA-256 checksum](https://github.com/themayankraut/linux-amlogic-sc2-images/releases/download/v0.1.0-beta2/jmsc200a-linux-0.1.0-beta2.zip.sha256)

**Already running beta1?** You don't need to reinstall. Follow
[Upgrading an installed box](docs/UPDATES.md#upgrading-an-installed-box-to-a-new-release) to
install the new kernel with the update bundle.

GitHub's **Code → Download ZIP** and **Source code** archives contain build sources only.
The [beta2 source tag](https://github.com/themayankraut/linux-amlogic-sc2-images/tree/v0.1.0-beta2)
matches the installer source and guides bundled in the ZIP.

The installer takes the Debian system from `images/rescue.img` and unpacks it onto
internal storage. The ZIP also contains the kernel, modules, device tree and rescue system.
You don't need a Debian ISO, a separate root filesystem download or a flashing tool.
**Do not flash `rescue.img` directly.** It is not a whole-device image.

## Quick start

1. Check that you have what's needed (next section).
2. [Verify the release ZIP](docs/INSTALL.md#step-1-download) against its `.zip.sha256`
   file and unpack the whole ZIP into a short path, e.g. `C:\jmsc200a`.
3. On the box, in Android: *Settings > Device Preferences > About*, tap *Build* 7 times, then
   *Developer options > USB debugging* on. Connect the box to the PC with a USB cable, and to your
   router with an Ethernet cable.
4. **Windows:** double-click `install.bat`. **Linux:** run `./install.sh`.
5. Choose **1) Install Linux** and follow the instructions. The installer checks everything first,
   verifies a partition backup on your PC (**excludes Android user data**), asks for your user name and password, and waits until
   Linux has started.
6. Log in: `ssh <your user>@jmsc200a.local`, or with a USB keyboard on the TV.

See [docs/INSTALL.md](docs/INSTALL.md) for the full guide.

## What you need

- A **Jio JMSC200A** that is **already unlocked and rooted** (adb as root, or `su`). This project
  does not cover unlocking or rooting. The installer refuses other models and locked boxes.
- Android must report a valid active slot (`_a` or `_b`) matching the boot settings.
  Only the `_b`-active layout has been tested on hardware.
- A **Windows 10/11 or Linux PC** with about 10 GB free disk space. Windows offers to download
  `adb` from Google if missing. On Linux, install `adb` first (`sudo apt install adb` on Debian/Ubuntu).
- An **Ethernet** connection for the box (Wi-Fi works after installation, see below).
- 30-60 minutes, and the box's own power adapter. Don't unplug the box during installation.

## What works

| Area | State | Notes |
|---|---|---|
| Boot | yes | Native from eMMC. Automatic fallback: second kernel, rescue system, then Android |
| CPU | yes | 4x Cortex-A55, frequency scaling 100-1512 MHz (higher frequencies not yet) |
| eMMC | yes | HS200 (about 114 MB/s read) |
| Ethernet | yes | 100 Mbit/s |
| Wi-Fi | yes* | RTL8822ES, 5 GHz 2x2, measured ~360 Mbit/s send / ~290 Mbit/s receive |
| Bluetooth | yes* | RTL8822ES over UART |
| USB | yes | Host port (USB 2.0) |
| HDMI | yes | Console and desktop up to 1080p60 |
| GPU | yes | Mali-G31 with panfrost (OpenGL ES 3.1) |
| Thermal | yes | CPU throttling from 85 °C |
| Hardware video decoding | no | 1080p plays with CPU decoding only, 4K does not |
| HDMI audio, HDMI CEC, IR remote | no | not yet |
| Suspend / resume | untested | |

\* Wi-Fi/Bluetooth need Realtek firmware that isn't in linux-firmware yet and isn't included here.
The installer copies it from **your own box's Android** during installation; it never leaves your
unit. See [docs/FIRMWARE.md](docs/FIRMWARE.md).

**Good for:** home server, NAS, Docker, Pi-hole/AdGuard Home, Home Assistant, SSH box, light desktop.
**Not good for:** media playback (no hardware decoding), anything needing HDMI audio.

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
- **Kernel updates are tried first.** Leave the box powered on for at least two minutes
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
| [docs/FIRMWARE.md](docs/FIRMWARE.md) | Wi-Fi / Bluetooth firmware |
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
Amlogic's vendor kernel, not mainline, and LibreELEC (mainline) needs hardware video decoding,
which doesn't work yet.

**Which boot slot does Linux use?**
The installer chooses the opposite partition automatically. If Android is running from
`_a`, Linux uses `boot_b`; if Android uses `_b`, Linux uses `boot_a`. Don't switch slots
manually. If the check reports conflicting slots, stop. If the backup no longer matches
your box's boot images, keep it and make a fresh backup before installing.

**Can I just flash files with fastboot?**
No. The boot settings (`env`) are different on every unit and hold its unlock state; they must be
changed in place on the box, with read-back verification. That's what the installer does.

## Sources and credits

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

This project is developed with an AI coding assistant (Claude, Anthropic, through Claude Code). It
does much of the hands-on work: building, testing on the hardware, and drafting code and
documentation. I direct the work, review every change and publish it, and I take responsibility for
it.

## Licence

Scripts, tools and documentation in this repository: GPL-2.0 (see LICENSE). The release images
contain the Linux kernel (GPL-2.0) and Debian packages under their own licences; the kernel source
is published in the repositories above.
