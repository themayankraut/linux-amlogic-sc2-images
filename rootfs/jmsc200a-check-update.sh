#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Shared by build-update and the target. Run in the bundle, with a private
# staging directory on the filesystem where the modules will be installed.
set -euo pipefail
export LC_ALL=C
fail() { echo "Invalid update: $*" >&2; exit 1; }
stage=$1
rel=$(cat RELEASE)
[[ $rel =~ ^[0-9]+\.[0-9]+\.[0-9]+-jmsc200a-[a-zA-Z0-9._+-]+$ && ${#rel} -le 64 ]] ||
	fail "invalid or reused release: $rel"
[[ $(cat VERSION) != 0.1.0-beta3 || $rel == 7.3.9-jmsc200a-b3 ]] || fail "wrong beta3 release"
mt=modules-$rel.tar.gz
img=boot-ml.img
size=$(stat -c %s "$img")
(( size > 4096 && size <= 24*1024*1024 )) || fail "image size (max 24 MiB)"
[[ $(head -c 8 "$img") == ANDROID! ]] || fail "Android magic"
# Exact v2 layout produced by mkbootv2.py. Check sizes before using them.
read -r k ka r ra second sa tags pg version _ < <(od -An -w40 -tu4 -j8 -N40 "$img")
(( pg == 4096 && version == 2 && k > 0 && r > 0 && second == 0 && sa == 0 &&
   ka == 17301504 && ra == 318767104 && tags == 256 &&
   (1 + (k+4095)/4096 + (r+4095)/4096)*4096 == size )) || fail "unexpected boot image header"
read -r dtbo lo hi hdr dtb < <(od -An -w20 -tu4 -j1632 -N20 "$img")
(( dtbo == 0 && lo == 0 && hi == 0 && hdr == 1660 && dtb == 0 )) || fail "bad v2 header"
dd if="$img" bs=64K iflag=skip_bytes,count_bytes skip=4096 count="$k" status=none |
	gzip -dc | grep -aF "Linux version $rel " >/dev/null || fail "kernel does not match the modules ($rel)"
dd if="$img" bs=64K iflag=skip_bytes,count_bytes skip=$((4096+(k+4095)/4096*4096)) count="$r" status=none |
	gzip -t || fail "damaged initramfs"

# The release tar contains only regular files and directories. Match the
# release literally (+ and . are valid in a kernel name), never as a regex.
tar --numeric-owner -tvzf "$mt" | awk -v root="$rel/" '
	NF != 6 || $1 !~ /^[-d]/ || index($6,root) != 1 ||
	$6 ~ /\/\.\.?($|\/)|[^A-Za-z0-9_+./-]/ || seen[$6]++ {exit 1}
	{bytes += $3}
	END {if (!bytes || bytes > 512*1024*1024) exit 1}
' || fail "unexpected module archive paths, types or size"
tar --no-same-owner --no-same-permissions -C "$stage" -xzf "$mt"
cd "$stage/$rel"
# (USB: jmsc200a-usb-mode needs the glue role switch, DWC2 and the NCM/ACM gadget)
for ko in aml-vdec-drv gpio_keys_polled dm-mod dwc3-meson-g12a dwc2 libcomposite usb_f_ncm usb_f_acm; do
	[[ -n $(find kernel -name "$ko.ko" -print -quit) ]] || fail "missing $ko"
done
bad=$(find kernel -type f -name '*.ko' -exec bash -c '
	rel=$1; shift
	grep -aFL "vermagic=$rel " "$@" || [[ $? == 1 ]]
' bash "$rel" {} +)
[[ -z $bad ]] || fail "wrong module vermagic: $bad"
