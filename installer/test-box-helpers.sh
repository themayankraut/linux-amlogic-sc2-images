#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Offline test for the box helpers in box/slot.sh (Wi-Fi chip detection and the choice of
# firmware source) and for the Wi-Fi parts of box/check.sh and box/stage1.sh, run against a
# fake SDIO sysfs. Usage: sh test-box-helpers.sh   (any POSIX sh: dash, busybox sh, mksh)
set -eu
cd "$(dirname "$0")"
HERE=$(pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

pass=0; fail=0
ok() { printf 'PASS  %s\n' "$1"; pass=$((pass + 1)); }
no() { printf 'FAIL  %s\n      got: %s\n' "$1" "$2"; fail=$((fail + 1)); }
expect() { # name got want
	if [ "$2" = "$3" ]; then ok "$1"; else no "$1 (want: $3)" "$2"; fi
}
has() { # name text needle
	case "$2" in *"$3"*) ok "$1" ;; *) no "$1 (want: $3)" "$2" ;; esac
}
lacks() { # name text needle
	case "$2" in *"$3"*) no "$1 (must not contain: $3)" "$2" ;; *) ok "$1" ;; esac
}

. "$HERE/box/slot.sh"

sdio() { # vendor:device ... -> fake /sys/bus/sdio/devices in $SDIO_DEVICES
	rm -rf "$SDIO_DEVICES"; mkdir -p "$SDIO_DEVICES"
	n=0
	for id in "$@"; do
		n=$((n + 1)); d="$SDIO_DEVICES/mmc2:000$n:1"; mkdir -p "$d"
		echo "0x${id%%:*}" > "$d/vendor"; echo "0x${id#*:}" > "$d/device"
	done
}

echo "--- sdio_ids / es_fw_wanted ---"
export SDIO_DEVICES="$T/sdio"
sdio 024c:a822; ES=$(sdio_ids)
expect "ES box: ids" "$ES" " 024c:a822"
sdio 024c:c822; CS=$(sdio_ids)
expect "CS box: ids" "$CS" " 024c:c822"
sdio; NONE=$(sdio_ids)
expect "no chip visible: ids empty" "$NONE" ""
sdio 02d0:4359; OTHER=$(sdio_ids)
expect "other chip: ids" "$OTHER" " 02d0:4359"
mkdir -p "$SDIO_DEVICES/nonsdio"   # no vendor file: skipped
expect "entry without vendor skipped" "$(sdio_ids)" " 02d0:4359"
es_fw_wanted "$ES" && ok "ES box: take firmware from Android" || no "ES box: take firmware from Android" "no"
es_fw_wanted "$NONE" && ok "no chip visible: take firmware (as before)" || no "no chip visible: take firmware" "no"
es_fw_wanted "$CS" && no "CS box: no ES firmware" "yes" || ok "CS box: no ES firmware"
es_fw_wanted "$OTHER" && no "other chip: no ES firmware" "yes" || ok "other chip: no ES firmware"

# the Wi-Fi blocks of check.sh (sections 8-9) and stage1.sh, run as they are in the scripts
sed -n '/^# 8\. Wi-Fi chip/,/^# 10\. /p' box/check.sh > "$T/check-wifi.sh"
sed -n '/^step "Wi-Fi \/ Bluetooth firmware/,/^wr_boot()/p' box/stage1.sh | sed '$d' > "$T/stage1-wifi.sh"
[ -s "$T/check-wifi.sh" ] && [ -s "$T/stage1-wifi.sh" ] || { echo "cannot find the Wi-Fi blocks"; exit 1; }
say() { echo "$1 $2"; }
step() { echo "== $*"; }
fail() { echo "STAGE1 ABORT: $*"; exit 1; }
D=$T/d; mkdir -p "$D"
printf '#!/bin/sh\nexit 1\n' > "$D/jmsc200a-fw"; chmod 755 "$D/jmsc200a-fw"
run_check() { ( . "$T/check-wifi.sh" ) 2>&1; }
run_stage1() { ( cd "$T" && . "$T/stage1-wifi.sh" ) 2>&1; }

echo "--- check.sh ---"
sdio 024c:c822; out=$(run_check)
has "CS: PASS line" "$out" "PASS Wi-Fi chip: RTL8822CS (024c:c822), supported via firmware-realtek (user-tested)"
has "CS: firmware from the image" "$out" "INFO Wi-Fi/Bluetooth firmware: comes with the image (Debian firmware-realtek)"
lacks "CS: no Android firmware source lines" "$out" "firmware source:"
sdio 024c:a822; out=$(run_check)
has "ES: PASS line" "$out" "PASS Wi-Fi chip: RTL8822ES (024c:a822)"
has "ES: Android firmware sources checked" "$out" "Bluetooth firmware source"
sdio 02d0:4359; out=$(run_check)
has "other: WARN" "$out" "WARN Wi-Fi chip: 02d0:4359 is not a supported chip"
lacks "other: no FAIL" "$out" "FAIL"
sdio; out=$(run_check)
has "none: WARN powered off" "$out" "WARN Wi-Fi chip: none found on SDIO"
has "none: Android firmware sources checked (as before)" "$out" "Bluetooth firmware source"

echo "--- stage1.sh ---"
sdio 024c:c822; out=$(run_stage1)
has "CS: firmware comes with the image" "$out" "RTL8822CS (024c:c822): its firmware comes with the image"
lacks "CS: no ES extraction" "$out" "Wi-Fi firmware"
expect "CS: nothing stored in fw/" "$(ls "$T/fw" | wc -l | tr -d ' ')" "0"
sdio 024c:a822; out=$(run_stage1)
has "ES: extraction attempted (no Android here: NOTE)" "$out" "NOTE: no Wi-Fi firmware found"
sdio 02d0:4359; out=$(run_stage1)
has "other: not supported note" "$out" "Wi-Fi chip 02d0:4359 is not supported"

echo "--- eMMC identity (emmc_id, check.sh) ---"
export EMMC_DEV="$T/emmc"; mkdir -p "$EMMC_DEV"
printf 'BJTD4R\n' > "$EMMC_DEV/name"; printf '0x000015\n' > "$EMMC_DEV/manfid"
printf '0x0100\n' > "$EMMC_DEV/oemid"; printf '0x4\n' > "$EMMC_DEV/prv"
printf '0x0\n' > "$EMMC_DEV/fwrev"; printf '0x300000000000000\n' > "$EMMC_DEV/firmware_version"
printf '0x8\n' > "$EMMC_DEV/rev"; printf '06/2021\n' > "$EMMC_DEV/date"
out=$(emmc_id)
expect "all fields" "$out" "name: BJTD4R
manfid: 0x000015
oemid: 0x0100
prv: 0x4
fwrev: 0x0
firmware_version: 0x300000000000000
rev: 0x8
date: 06/2021"
rm -f "$EMMC_DEV/firmware_version" "$EMMC_DEV/rev"
out=$(emmc_id)
has "missing field: unknown" "$out" "firmware_version: unknown"
has "other fields still shown" "$out" "name: BJTD4R"
out=$(EMMC_DEV="$T/none"; emmc_id)
expect "no eMMC directory: 8 lines, all unknown" "$(echo "$out" | grep -c ': unknown$')" "8"
grep 'emmc_id |' box/check.sh > "$T/check-emmc.sh"
expect "check.sh calls emmc_id once" "$(wc -l < "$T/check-emmc.sh" | tr -d ' ')" "1"
out=$( . "$T/check-emmc.sh" )
has "check.sh: INFO name line" "$out" "INFO eMMC name: BJTD4R"
has "check.sh: INFO prv line" "$out" "INFO eMMC prv: 0x4"
lacks "check.sh: never FAIL" "$out" "FAIL"

echo ""
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
