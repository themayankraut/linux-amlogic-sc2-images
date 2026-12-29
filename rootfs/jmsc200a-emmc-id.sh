#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Print the eMMC's identity for bug reports: model, manufacturer, firmware and size, one
# "eMMC <field>: <value>" line each from sysfs ("unknown" where the kernel does not show a
# field). Read-only. The rescue system's logs include it (jmsc200a-debug, jmsc200a-autoinstall,
# which the PC installer's diagnostics read); it can also be run by hand.
# fwrev is the CID field (0 on most eMMC 4.x and newer); firmware_version is the eMMC
# firmware the card reports, rev its EXT_CSD revision (the eMMC version).
set -u
d=""
for b in "${JMSC200A_SYS_BLOCK:-/sys/block}"/mmcblk*; do
	[ "$(cat "$b/device/type" 2>/dev/null)" = MMC ] && { d=$b; break; }
done
if [ -n "$d" ]; then echo "eMMC device: ${d##*/}"; else echo "eMMC device: unknown"; fi
s=$(cat "$d/size" 2>/dev/null) || s=""
case "$s" in
'' | *[!0-9]*) echo "eMMC size: unknown" ;;
*) echo "eMMC size: $((s * 512)) bytes" ;;
esac
for f in name manfid oemid prv fwrev firmware_version rev date; do
	v=$(cat "$d/device/$f" 2>/dev/null) || v=""
	echo "eMMC $f: ${v:-unknown}"
done
