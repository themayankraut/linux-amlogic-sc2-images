# Changelog

## Unreleased

- Upgrade installed boxes without reinstalling: `jmsc200a-update` and a
  `jmsc200a-linux-update-VERSION.tar.gz` bundle with the kernel and its
  modules. The new modules are installed beside the current ones, and
  the kernel goes through the existing trial and automatic fallback.
  Guide: [docs/UPDATES.md](docs/UPDATES.md#upgrading-an-installed-box-to-a-new-release).
- The beta2 update bundle is published separately for beta1 boxes. It
  contains the same kernel and modules as the beta2 ZIP. On the build
  host, the update script passed its error checks and a full run in a
  copy of the beta1 system; it has not yet been run on a JMSC200A.
  Claude (Anthropic) assisted with the update tool and guide.

## 0.1.0-beta2 (pre-release)

- Fix [#3](https://github.com/themayankraut/linux-amlogic-sc2-images/issues/3):
  RTL8822ES can start Wi-Fi when the box supplies only runtime firmware.
  Wake-on-WLAN and scheduled scans are advertised only with the optional
  image. Thanks to dexapro-on-lexapro for the report and workaround.
- Rebuild Linux `7.3.9-jmsc200a` and its modules from `d1b216ba34a6`
  plus the RTL8822E fix (source tree `07957905b3607544f42ed279a12174bbd1a657f6`)
  with [board config 0573211](https://github.com/themayankraut/linux-amlogic-sc2-patches/commit/0573211d16e4b1722797ac9e4209a98e430bd7f6).
  Enables Docker bridge networking, NAT and port publishing. Docker is
  not preinstalled.
- On a development JMSC200A, Docker 26.1.5 with iptables-nft reached
  the internet from a container and served HTTP to a PC through a
  published port. This was a kernel test, not a full beta2 installation.
- Wi-Fi and Bluetooth disconnect reports remain under investigation.
  OpenAI assisted with the driver change, testing and release preparation.

- Document the kernel configuration needed for Docker bridge networking
  and published ports, with a pre-packaging check for image builders
  ([#2](https://github.com/themayankraut/linux-amlogic-sc2-images/issues/2)).
  The beta1 download still contains the original kernel and modules.

## 0.1.0-beta1 (pre-release)

The `v0.1.0-beta1` tag was corrected from `3df336e` to `cf90b8e`, the commit used to
build the published installer. The release assets are unchanged. If you fetched the
original tag, refresh it with `git fetch origin +refs/tags/v0.1.0-beta1:refs/tags/v0.1.0-beta1`.

ZIP SHA-256: `6ed9019cda889912eaf48be5b21be7c2a4a0f6577d441ae525259200ad116e58`.

First installable release: `jmsc200a-linux-0.1.0-beta1.zip` with a PC installer for Windows
(`install.bat`) and Linux (`install.sh`).

- Debian 13 (trixie) arm64, built with debootstrap; NetworkManager (`nmtui` for Wi-Fi), SSH,
  `sudo`, avahi (`jmsc200a.local`), btrfs snapshots before every `apt` run and daily.
- Kernel: mainline Linux 7.3.9 + the SC2/JMSC200A series, `sc2-v7.3.9` tag `sc2-v7.3.9-v5.2`
  (published commit `d1b216ba34a6`, same tree as the build at `c2edde420b`).
- Installer: file verification, adb download offer, root detection (adb root / `su`), read-only box
  check, verified full backup to the PC, user account and optional SSH key, typed
  `I ACCEPT THE RISK`, unattended stage 2 and first start, waiting for Linux on the network,
  diagnostics, return to stock Android over SSH or adb.
- Wi-Fi/Bluetooth firmware taken from each box's own Android at installation (`jmsc200a-fw`).
- Bundle offline installation and recovery guides with the installer. Check that the
  Debian system archive is present in the rescue image before packaging.
- Boot ladder: current kernel x2, fallback kernel, rescue system (held once it has started), Android.
  The rescue system now runs the mainline fallback kernel; no vendor kernel or vendor module is
  used.
- No keys, passwords, fixed addresses or firmware in the images; SSH host keys are created on
  each box.
- Fixed first-login account creation with the ARM64 BusyBox initramfs. The TV now shows
  Ethernet IPv4 and separate login instructions for Debian and rescue. Windows discovery
  also tries IPv6.
- Confirm boots after two minutes and multi-user startup. A fallback boot cannot approve
  a failed trial. Preserve pending repair if writing the previous kernel back fails.
  Leave the boot counter unchanged if the cache cannot be mounted to check for a trial.
- Detect the inactive boot partition automatically. Cross-check Android, both U-Boot
  copies and the backup before installation. Use the selected partition through recovery.

### Test log

The box-side flow (check, backup, stage 1, rescue, stage 2, fresh install, snapshots, rollback from
Linux and from the rescue system, kernel trial promotion and rejection, env copy divergence, return
to stock with factory reset) was tested on a second JMSC200A (hardware id V06, Android 24.2.15,
slot `_b`) on 2026-12-17 with the development build (vendor-kernel rescue). Offline for this
release: env generator Python/C byte-identical, shell syntax and shellcheck, PowerShell parse.
On December 18 the mainline-rescue installer reached Debian first boot on box 2 after a
verified PC backup, but account provisioning failed. The fix passed an offline ARM64 test.
The Windows retest with `2e1cbeb` verified 33 backup images, selected `boot_a` and booted
Debian through mainline rescue. The read-only `boot_b` matched its backup SHA-256. SSH key
and password login, sudo and the Ethernet login banner passed. The updater refused an early
update. Boot confirmation reset both environment copies at 124 seconds and created a daily
snapshot. Rolling back a manual snapshot removed a new file in `/etc` and kept one in `/home`.
Reinstalling the packaged kernel as a trial left it pending on attempt 1 until the timer
promoted it at 124 seconds and cleared the marker.

On a second trial of the same image, two early reboots selected the fallback at offset
zero. Attempt 3 refused promotion at 125 seconds. Rescue restored the good kernel, verified
both counter copies and restarted Debian at offset 24 MiB. The trial marker was gone;
the restored kernel and active Android boot partition matched their expected SHA-256 hashes.
The cache-mount failure regression passed with simulated mounts on x86-64 and the V06 box.

**Remaining hardware checks:** validate the rebuilt ZIP including the cache guard
and exercise stock restore with the updated mainline rescue build.

### Known limitations

- Only the `_b`-active layout has been used on hardware. Both slot directions have
  offline coverage.
- No hardware video decoding, HDMI audio, CEC or IR remote yet; CPU limited to 1512 MHz.
- No automatic rollback after failed starts (rescue system + `jmsc200a-rollback` instead).
- Tested on the author's units only.
