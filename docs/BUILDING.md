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
[JMSC200A configuration fragment](https://github.com/themayankraut/linux-amlogic-sc2-patches/blob/main/config/jmsc200a.fragment).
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
that are already installed (see UPDATES.md). Publish all four files as release assets.

Each release must have its own kernel release string (`make kernelrelease`). An installed box
keeps the previous kernel's modules for the fallback and recovery path, so the new modules are
installed beside them under their own name. `update.sh` refuses a bundle whose release string
is already running. Use a new `LOCALVERSION` suffix when a release reuses the same stable kernel.
The ZIP includes the offline guides. Never package an extracted test folder or device backups.

`REUSE_ROOTFS=1` refreshes project scripts, tools, systemd units and login banners in
the cached roots. Only use it with pristine build roots and the same kernel and modules.
Rebuild from scratch after changing packages, kernel files or base configuration.

The root filesystems contain no keys, passwords, fixed addresses or firmware: the user account,
SSH host keys and firmware are created on each box.
