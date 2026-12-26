#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Kernel + device tree trial install and rescue repair, with regular files only
# (no devices, mounts or box): jmsc200a-kernel install IMG [DTB] and jmsc200a-trial-repair.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
cd "$t"
mkdir -p bin cdir/good-kernel
fix() { # SCRIPT OUT: point devices and paths at files in $t
	sed -e "s|/var/lib/jmsc200a|$t/cdir|g" -e "s|/dev/jmsc200a-boot|$t/boot.img|g" \
		-e "s|/usr/local/sbin/jmsc200a-env|$t/bin/jmsc200a-env|g" \
		-e 's|/proc/sys/vm/drop_caches|/dev/null|g' -e 's|-b "\$BA"|-f "$BA"|g' \
		-e 's|\[ "\$(readlink "\$BA")" = "/dev/\$([^)]*)" \]|true|' "$1" > "$2"
	grep -q readlink "$2" && { echo "test setup: slot check not replaced in $1"; exit 1; } || true
}
fix "$repo/rootfs/jmsc200a-kernel.sh" kernel.sh
fix "$repo/rootfs/jmsc200a-trial-repair.sh" repair.sh
cat > bin/jmsc200a-env <<'EOF'
#!/bin/sh
case "$1" in
get) [ "${PAIRED:-1}" = 1 ] && echo 'setenv linux_dtb 0x3000000; store read ${dtb_mem_addr} boot_b ${linux_dtb} 0x40000' || echo 'store read ${dtb_mem_addr} boot_b 0x3000000 0x40000' ;;
set) echo "$@" >> "$T/env.log" ;;
esac
EOF
printf '#!/bin/sh\necho reboot >> "$T/env.log"\n' > bin/reboot
printf '#!/bin/sh\nexit 0\n' > bin/sleep
chmod +x bin/*
export T=$t PATH="$t/bin:$PATH"
mkimg() { { printf 'ANDROID!'; head -c 8192 /dev/urandom; } > "$1"; }
mkdtb() { { printf '\320\015\376\355'; printf 'jio,jmsc200a %s' "$2"; head -c 900 /dev/zero; } > "$1"; }
at() { dd if=boot.img bs=1M skip="$1" count=1 status=none | head -c "$(stat -c %s "$2")" | cmp -s - "$2"; }
truncate -s 64M boot.img
mkimg good.img; mkdtb good.dtb good; mkimg new.img; mkdtb new.dtb new
cp good.img cdir/good-kernel/boot-ml.img; cp good.dtb cdir/good-kernel/fire.dtb
dd if=good.img of=boot.img bs=1M seek=24 conv=notrunc status=none
dd if=good.dtb of=boot.img bs=1M seek=48 conv=notrunc status=none
dd if=good.dtb of=boot.img bs=1M seek=52 conv=notrunc status=none
pass() { echo "PASS  $*"; }

# 1. kernel + device tree trial
sh kernel.sh install new.img new.dtb > out 2>&1 || { cat out; exit 1; }
at 24 new.img && at 48 new.dtb && at 52 good.dtb
[[ $(wc -w < cdir/kernel-trial) == 4 ]] && cmp -s cdir/trial.dtb new.dtb
pass "install IMG DTB: kernel at 24, device tree at 48, fallback tree at 52 untouched"
sh kernel.sh install new.img new.dtb > out 2>&1 && { echo "second trial accepted"; exit 1; }
pass "second install refused while a trial is pending"

# 2. rescue repair restores both
sh repair.sh > out 2>&1 || { cat out; exit 1; }
at 24 good.img && at 48 good.dtb && at 52 good.dtb
[[ ! -e cdir/kernel-trial && ! -e cdir/trial.dtb ]] && grep -q 'linux_tries 0' env.log && grep -q reboot env.log
pass "trial repair restores the good kernel and device tree, resets the counter"

# 3. device tree refused when the boot settings use one tree for all kernels
PAIRED=0 sh kernel.sh install new.img new.dtb > out 2>&1 && { echo "unpaired accepted"; exit 1; }
at 24 good.img && at 48 good.dtb && [[ ! -e cdir/kernel-trial ]]
pass "device tree refused on an old (unpaired) boot chain, nothing written"

# 4. invalid device trees refused
head -c 1000 /dev/urandom > bad.dtb
sh kernel.sh install new.img bad.dtb > out 2>&1 && { echo "bad dtb accepted"; exit 1; }
{ printf '\320\015\376\355'; printf 'other,board'; head -c 900 /dev/zero; } > other.dtb
sh kernel.sh install new.img other.dtb > out 2>&1 && { echo "foreign dtb accepted"; exit 1; }
at 24 good.img && at 48 good.dtb && [[ ! -e cdir/kernel-trial ]]
pass "corrupt and non-JMSC200A device trees refused, nothing written"

# 5. kernel-only install keeps the device tree
sh kernel.sh install new.img > out 2>&1 || { cat out; exit 1; }
at 24 new.img && at 48 good.dtb && [[ $(wc -w < cdir/kernel-trial) == 2 && ! -e cdir/trial.dtb ]]
pass "kernel-only install leaves the device tree alone (2-field marker)"
rm -f env.log
sh repair.sh > out 2>&1 || { cat out; exit 1; }
at 24 good.img && at 48 good.dtb
pass "repair after a kernel-only trial"

# 6. no good device tree on cache: a device tree trial is refused
rm cdir/good-kernel/fire.dtb
sh kernel.sh install new.img new.dtb > out 2>&1 && { echo "accepted without good dtb"; exit 1; }
at 24 good.img && [[ ! -e cdir/kernel-trial ]]
pass "device tree trial refused without a good device tree on cache"
sh kernel.sh status > out 2>&1; grep -q 'device tree updates: supported' out
pass "status reports device tree update support"
echo 'KERNEL DTB TEST PASS'
