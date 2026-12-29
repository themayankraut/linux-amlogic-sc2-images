#!/system/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Stage 1 of the installation, run as root in Android by the PC installer, in
# ONE command (so nothing can change between the env write and the reboot):
#   1. re-check the box (model, unlocked, active slot) and the backup marker
#   2. verify the release files and the per-install files (user, password)
#   3. take the Wi-Fi/Bluetooth firmware from THIS box's own Android
#   4. inactive boot partition: mainline image @0 (fallback/rescue) and @24M, dtb @48M and fallback dtb @52M (readback-verified)
#   5. cache: write the rescue system (readback-verified), then store the
#      unit's firmware, the user setup and the first-boot marker in it
#   6. env: add the Linux boot chain to the box's own live env (jmsc200a-env
#      native) and write both copies with md5 precheck + readback verification
#   7. reboot into the rescue system (linux_tries=3), which finishes on its own
# Nothing outside the inactive boot partition, cache and env is written here. userdata (Android's
# user data) is erased later, by the rescue system.
D=/data/local/tmp/jmsc200a
BN=/dev/block/by-name
E=$D/jmsc200a-env
cd $D || { echo "STAGE1 ABORT: no $D"; exit 1; }

fail() { echo "STAGE1 ABORT: $*"; echo "STAGE1 RESULT: FAILED"; exit 1; }
step() { echo "== $*"; }


step "box"
[ "$(id -u)" = 0 ] || fail "not running as root"
[ "$(getprop ro.product.model)" = JMSC200A ] || fail "not a JMSC200A"
[ "$(getprop ro.boot.verifiedbootstate)" = orange ] || fail "bootloader not unlocked"
for p in boot_a boot_b cache env userdata; do [ -b "$BN/$p" ] || fail "partition $p missing"; done
[ "$(blockdev --getsize64 $BN/cache)" = 1610612736 ] || fail "cache is not 1536 MiB"
[ -f backup-verified ] || fail "no verified backup on the PC (run the installer's backup step)"


step "release files"
sha256sum -c STAGE1.SHA256SUMS >/dev/null 2>&1 ||
	{ sha256sum -c STAGE1.SHA256SUMS 2>&1 | grep -v ': OK'; fail "release files damaged (copy again)"; }
echo "   all release files OK"

. "$D/slot.sh" || fail "slot helper missing"
CUR=$(md5sum "$BN/env" | cut -d' ' -f1)
detect_slot "$E" || fail "unknown or inconsistent slot, boot partitions or environment"
echo "   Android active: $ACTIVE; Linux target: $BOOT"
for p in env boot_a boot_b; do
	want=$(sed -n "s/^\\([0-9a-f]*\\)  $p\\.img\$/\\1/p" backup-verified)
	if [ "$p" = env ]; then
		[ -n "$want" ] && [ "$want" = "$(sha256sum < backup-env.img | cut -d' ' -f1)" ] &&
			[ "$("$E" inactive backup-env.img)" = "$BOOT" ] &&
			[ -n "$("$E" get "$BN/env" 'serial#')" ] &&
			[ "$("$E" get backup-env.img 'serial#')" = "$("$E" get "$BN/env" 'serial#')" ] ||
			fail "backup does not match this box and slot; take a fresh backup"
		rm -f backup-env.img
		continue
	fi
	[ -n "$want" ] && [ "$want" = "$(sha256sum < "$BN/$p" | cut -d' ' -f1)" ] ||
		fail "$p differs from the verified backup; take a fresh backup"
done
ML=$(mk_blkdevparts) || fail "cannot read the partition table"
printf '%s\n' "$ML" > ml_parts.txt
echo "   partition table: $(echo "$ML" | tr ',' '\n' | wc -l) partitions"
$E native $BN/env env-new.img ml_parts.txt --tries 3 || fail "cannot build the new env from this box's own env"
$E check env-new.img | grep -q 'verdict: SAFE' || fail "generated env is not safe"
$E check env-new.img | grep -q 'linux boot chain: present' || fail "generated env has no Linux chain"

step "your user account"
[ -f install-user ] || fail "missing install-user"
grep -q '^USER=[a-z][a-z0-9_-]*$' install-user || fail "invalid install-user"
[ -f install-password ] || fail "missing install-password"
PSZ=$(stat -c %s install-password)
[ "$PSZ" -ge 1 ] && [ "$PSZ" -le 256 ] || fail "invalid install-password"
[ -f user-authorized_keys ] || : > user-authorized_keys
echo "   user: $(sed -n 's/^USER=//p' install-user)"
[ -s user-authorized_keys ] && echo "   SSH key: yes" || echo "   SSH key: none (password login)"

step "Wi-Fi / Bluetooth firmware from this box's own Android"
rm -rf fw; mkdir -p fw || fail "mkdir fw"
CHIP=$(sdio_ids)
if ! es_fw_wanted "$CHIP"; then
	case "$CHIP" in
	*024c:c822*) echo "   RTL8822CS (024c:c822): its firmware comes with the image (Debian firmware-realtek)" ;;
	*) echo "   NOTE: Wi-Fi chip$CHIP is not supported; Wi-Fi and Bluetooth will not work (Ethernet does)" ;;
	esac
else
	KO=""
	for c in /vendor/lib/modules/8822es.ko /vendor/lib/modules/8822cs.ko /vendor/lib/modules/8822e.ko; do
		[ -f "$c" ] && KO=$c && break
	done
	if [ -n "$KO" ] && $D/jmsc200a-fw "$KO" fw >/dev/null 2>&1 && [ -s fw/rtw8822e_fw.bin ]; then
		echo "   Wi-Fi firmware: $(stat -c %s fw/rtw8822e_fw.bin) bytes from $KO"
	else
		echo "   NOTE: no Wi-Fi firmware found; Wi-Fi will not work (Ethernet does)"
		rm -f fw/rtw8822e_fw.bin fw/rtw8822e_wow_fw.bin
	fi
	BTF=""; BTC=""
	for c in /vendor/firmware/rtl8822es_8822cs_fw /vendor/firmware/rtl8822es_fw /vendor/firmware/rtl8822e_8822c_fw; do
		[ -f "$c" ] && BTF=$c && break
	done
	for c in /vendor/firmware/rtl8822es_8822cs_config /vendor/firmware/rtl8822es_config /vendor/firmware/rtl8822e_8822c_config; do
		[ -f "$c" ] && BTC=$c && break
	done
	if [ -n "$BTF" ] && [ -n "$BTC" ]; then
		cp "$BTF" fw/rtl8822es_fw.bin && cp "$BTC" fw/rtl8822es_config.bin || fail "copy Bluetooth firmware"
		echo "   Bluetooth firmware: from $BTF"
	else
		echo "   NOTE: no Bluetooth firmware found; Bluetooth will not work"
	fi
fi

wr_boot() { # FILE OFFSET_MIB WHAT
	sz=$(stat -c %s "$1")
	dd if="$1" of="$BN/$BOOT" bs=1M seek="$2" conv=notrunc 2>/dev/null || fail "write $3"
	sync
	echo 3 > /proc/sys/vm/drop_caches
	cnt=$(( (sz + 1048575) / 1048576 ))
	md=$(dd if="$BN/$BOOT" bs=1M skip="$2" count=$cnt 2>/dev/null | head -c "$sz" | md5sum | cut -d' ' -f1)
	[ "$md" = "$(md5sum < "$1" | cut -d' ' -f1)" ] || fail "$3 readback"
	echo "   $3 verified ($sz bytes at +$2 MiB)"
}

[ "$(getprop ro.boot.slot_suffix)" = "$ACTIVE" ] &&
	[ "$("$E" inactive "$BN/env")" = "$BOOT" ] || fail "slot changed"
step "$BOOT (the unused Android slot): kernels and device tree"
wr_boot boot-ml.img 0 "fallback kernel"
wr_boot boot-ml.img 24 "kernel"
wr_boot fire.dtb 48 "device tree"
wr_boot fire.dtb 52 "fallback device tree"
# clear the old log areas (56-64 MiB) so diagnostics only show this installation
dd if=/dev/zero of="$BN/$BOOT" bs=1M seek=56 count=8 conv=notrunc 2>/dev/null
sync

step "cache: rescue system"
grep -q " /cache " /proc/mounts && { umount /cache || fail "cannot unmount /cache (restart Android and try again)"; }
grep -q " /cache " /proc/mounts && fail "/cache still mounted"
RSZ=$(stat -c %s rescue.img)
[ "$RSZ" -lt 1610612736 ] || fail "rescue.img larger than the cache partition"
dd if=rescue.img of=$BN/cache bs=1M conv=notrunc 2>/dev/null || fail "write cache"
sync
echo 3 > /proc/sys/vm/drop_caches
rmd=$(dd if=$BN/cache bs=1M 2>/dev/null | head -c $RSZ | md5sum | cut -d' ' -f1)
[ "$rmd" = "$(md5sum < rescue.img | cut -d' ' -f1)" ] || fail "rescue readback"
echo "   rescue system verified ($RSZ bytes)"

step "cache: this box's firmware and your account for the rescue system"
rm -rf cachemnt; mkdir -p cachemnt
mount -t ext4 -o rw,noatime $BN/cache cachemnt || fail "cannot mount the rescue filesystem"
J=cachemnt/debian/var/lib/jmsc200a
cfail() { umount cachemnt 2>/dev/null; fail "$*"; }
[ -x cachemnt/debian/usr/local/sbin/jmsc200a-stage2 ] || cfail "rescue image has no jmsc200a-stage2"
mkdir -p "$J/payload" || cfail "payload dir"
for f in fw/*.bin; do
	[ -f "$f" ] && { cp "$f" "$J/payload/" || cfail "cannot store $f"; }
done
cp install-user "$J/install-user" || cfail "cannot store install-user"
cp install-password "$J/install-password" && chmod 600 "$J/install-password" || cfail "cannot store install-password"
if [ -s user-authorized_keys ]; then
	cp user-authorized_keys "$J/user-authorized_keys" && chmod 600 "$J/user-authorized_keys" ||
		cfail "cannot store user-authorized_keys"
fi
: > "$J/auto-install" || cfail "cannot write the auto-install marker"
sync
umount cachemnt || fail "cannot unmount the modified cache filesystem"
mount -t ext4 -o ro,noatime $BN/cache cachemnt || fail "cannot remount cache for verification"
cmp -s install-user "$J/install-user" && cmp -s install-password "$J/install-password" &&
	[ -f "$J/auto-install" ] || cfail "cache readback (account files)"
for f in fw/*.bin; do
	[ -f "$f" ] && { cmp -s "$f" "$J/payload/${f#fw/}" || cfail "cache readback: $f"; }
done
umount cachemnt
rm -f install-password
sync
echo "   verified"

step "boot settings (env): add the Linux boot chain"
[ "$(getprop ro.boot.slot_suffix)" = "$ACTIVE" ] || fail "active slot changed"
$E write $BN/env env-new.img "$CUR" || fail "env write (nothing was rebooted; the old env is in place)"
$E check $BN/env | grep -q 'verdict: SAFE' || fail "env final check"
$E check $BN/env | grep -q 'linux boot chain: present' || fail "env final check: chain missing"
echo "   boot chain written and verified (both copies)"

step "restarting into the rescue system; it finishes the installation by itself"
sync
echo "STAGE1 RESULT: OK"
sleep 2
reboot
