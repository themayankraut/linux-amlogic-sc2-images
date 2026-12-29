# Building a release

The release zip is built on an x86-64 Debian or Ubuntu machine (WSL2 works) as root.

## Requirements

```
sudo apt install debootstrap qemu-user-static gcc-aarch64-linux-gnu rsync zip e2fsprogs python3
```

`build-rootfs.sh` registers the `qemu-aarch64` binfmt handler with the `F` flag itself if it is
missing (on WSL2 the registration is lost when the WSL VM stops).

## Kernel

Build the kernel from [linux-amlogic-sc2](https://github.com/themayankraut/linux-amlogic-sc2)
(branch `sc2-v7.3.9`) with the
[JMSC200A configuration fragment](https://github.com/themayankraut/linux-amlogic-sc2-patches/blob/main/config/jmsc200a.fragment)
and, for beta3 and beta3.1, the
[beta3 fragment](https://github.com/themayankraut/linux-amlogic-sc2-patches/blob/main/config/beta3.fragment)
(see the patches repository README for the exact steps). Beta3.1: tag `sc2-v7.3.9-v6.1`.
For Docker bridge networking, check the final `.config` after `olddefconfig`:

```sh
for option in NF_NAT NF_TABLES NFT_NAT NFT_MASQ NFT_COMPAT NETFILTER_XT_NAT \
              IP_NF_NAT IP6_NF_NAT BRIDGE_NETFILTER VETH; do
    grep -Eq "^CONFIG_${option}=[ym]$" .config || { echo "Missing $option"; exit 1; }
done
```

Package the kernel and modules from the same build. Use a fresh work
directory when changing the kernel, even if `kernelrelease` is unchanged.
The published beta1 ZIP predates this configuration. Disabling Docker's
firewall rules is not a substitute for NAT when publishing ports.

Put these files into one directory:

| File | What |
|---|---|
| `Image.gz` | the kernel |
| `fire.dtb` | `meson-sc2-s905x4-jio-jmsc200a.dtb` |
| `modules-<release>.tar.gz` | `lib/modules/<release>` packed relative to `lib/modules` |

The initramfs takes the btrfs module stack listed in `tools/initramfs/mainline/modules.order`
from that modules tar, and BusyBox from Debian's `busybox-static` package; no binaries are kept in
this repository.

## Build

```
sudo build/build-release.sh VERSION KERNEL_DIR WORK_DIR OUT_DIR
```

It builds the static arm64 tools (`jmsc200a-env`, `jmsc200a-fw`, `jmsc200a-subvol`), `boot-ml.img`
(kernel + initramfs), the Debian 13 root filesystems with debootstrap (`build-rootfs.sh`), the
stage-2 payload, `rescue.img` and finally `OUT_DIR/jmsc200a-linux-VERSION.zip` with `SHA256SUMS`.
The main Debian filesystem is stored inside `images/rescue.img` at
`/debian/var/lib/jmsc200a/payload/main-rootfs.tar.gz`, alongside the kernel modules.
The mainline initramfs unpacks it into the `@` btrfs subvolume on first installation.
It also writes `OUT_DIR/jmsc200a-linux-update-VERSION.tar.gz` and its `.sha256`
(`build/build-update.sh`): the same `boot-ml.img` and modules tar plus `update.sh`, for boxes
that are already installed (see UPDATES.md). The beta3 bundle also includes board
services, the non-emulating OP-TEE supplicant and the two optional media packages.
The server build makes both packages in its own arm64 build root unless
`UPDATE_DEBS=DIR` points to prebuilt `jmsc200a-gst-v4l2codecs-fix` and
`jmsc200a-libva-v4l2-request` arm64 packages (one of each). To build the bundle
alone from those outputs:

```sh
TOOLS_DIR=WORK_DIR/tools UPDATE_DEBS=WORK_DIR/debs \
  bash build/build-update.sh 0.1.0-beta3 KERNEL_DIR WORK_DIR/boot-ml.img OUT_DIR
```

The beta3 update bundle is built for tests only and is not published: it replaces the kernel
and modules but not the device tree, so beta2 to beta3 is a fresh installation (see UPDATES.md). A bundle that also
replaces the device tree must ship `fire.dtb` and run `jmsc200a-kernel install boot-ml.img
fire.dtb`. Use the installer's `boot-ml.img`, with its provisioning initramfs. The beta3
kernel release must be `7.3.9-jmsc200a-b3`, with the integrated `aml-vdec-drv`,
`gpio_keys_polled` and `dm-mod` modules. The bundle excludes vendor firmware.

**0.1.0-beta3.1** (published, for beta3 installations): `build-update.sh 0.1.0-beta3.1` builds
a different bundle: `boot-ml.img`, `fire.dtb`, the modules tar, `check.sh`, `modcmp.py`, `update.sh`
(= `rootfs/jmsc200a-update-beta3.sh`) and `box/` with the arm64 env tool from `TOOLS_DIR` and this
release's box scripts (no `UPDATE_DEBS`). `build-release.sh` makes it for both variants; the
archive is reproducible (sorted names, owner 0/0, file times from `SOURCE_DATE_EPOCH` or the
modules tar, `gzip -n`), so both builds give the same file. `build/test-update-beta3.sh` tests
it offline.

Each release must have its own kernel release string (`make kernelrelease`). An installed box
keeps the previous kernel's modules for the fallback and recovery path, so the new modules are
installed beside them under their own name. `update.sh` refuses a bundle whose release string
is already running. Use a new `LOCALVERSION` suffix when a release reuses the same stable kernel.
The one exception is beta3.1: its kernel keeps beta3's release `7.3.9-jmsc200a-b3` because its
modules are the same code (the four kernel commits change only built-in eMMC code); its update
keeps the installed modules and refuses unless `modcmp.py` finds them identical apart from the
build ID.
The ZIP includes the offline guides. Never package an extracted test folder or device backups.

`REUSE_ROOTFS=1` refreshes project scripts, tools, systemd units and login banners in
the cached roots. Only use it with pristine build roots and the same kernel and modules.
Rebuild from scratch after changing packages, kernel files or base configuration.

The root filesystems contain no keys, passwords, fixed addresses or firmware: the user account,
SSH host keys and firmware are created on each box.

## Desktop variant

```
sudo apt install cmake curl gpg
sudo VARIANT=desktop build/build-release.sh VERSION KERNEL_DIR WORK_DIR OUT_DIR
```

builds `jmsc200a-linux-desktop-VERSION.zip`: the same kernel, installer, rescue system and
update bundle, with LXQt 2.1 on Wayland (labwc), greetd/tuigreet, PipeWire, Firefox (from
Mozilla's repository), mpv, Showtime and Kodi in the main system (`build/build-desktop.sh`).
Without `VARIANT` the server image is built exactly as before. Use a separate `WORK_DIR`.

Packages not in Debian 13 are built from pinned sources (URL + sha256 or commit) in an arm64
Debian 13 build root under qemu-user (`build/lib-arm64-chroot.sh`, `WORK_DIR/buildroot`, about
an hour the first time; `SNAPSHOT=` pins all Debian packages to snapshot.debian.org):

| Script | Package | Time (qemu-user) |
|---|---|---|
| `build-libva-v4l2-request.sh` | VA-API driver for the stateless decoder | ~15 min |
| `build-lxqt-wayland-session.sh` | LXQt Wayland session for LXQt 2.1 | a few minutes |
| `build-gst-v4l2codecs-fix.sh` | GStreamer v4l2codecs plugin with the 1.26.5 HEVC crop fix (dpkg-divert) | ~10 min |
| `build-pipewire-bt-aac.sh` | optional Bluetooth AAC module (release asset only, never in an image) | ~6 min |
| `build-ffmpeg-v4l2request.sh` | FFmpeg 9.0.2 + V4L2 request hwaccels in /opt | 1-1.5 h |
| `build-kodi.sh` | Kodi 22 (GBM, DRM PRIME) in /opt | 5-8 h (40 min on arm64 hardware) |

The FFmpeg and Kodi packages are not built by `build-release.sh`; put them into
`DESKTOP_DEBS=DIR` (built before with the scripts above). Without them the image gets Debian's
Kodi 21 (hardware decoding through VA-API only). Nothing proprietary is included: the video
firmware comes from the box itself, Widevine is an opt-in download (`jmsc200a-widevine`).
