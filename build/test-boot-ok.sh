#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Exercise the confirmation script with regular files, without devices or mounts.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
cd "$t"
mkdir -p bin cache/debian/var/lib/jmsc200a/good-kernel
d=cache/debian/var/lib/jmsc200a
sed -e 's|/usr/local/sbin/|./bin/|g' -e 's|/mnt/jmsc200a-cache|cache|g' \
	-e 's|/dev/jmsc200a-boot|boot.img|g' -e 's|-b /dev/cache|-d cache|' \
	-e 's|/proc/cmdline|cmdline|g' -e 's|/run/jmsc200a-boot-ok|confirmed|g' \
	-e 's|/dev/env|env.img|g' "$repo/rootfs/jmsc200a-boot-ok.sh" > confirm.sh
printf '#!/bin/sh\necho "$@" > env.log\n' > bin/jmsc200a-env
for cmd in mountpoint sync; do printf '#!/bin/sh\nexit 0\n' > "bin/$cmd"; done
chmod +x bin/*
export PATH="$t/bin:$PATH"
printf 'previous' > "$d/good-kernel/boot-ml.img"
printf 'trial' > "$d/trial.img"
dd if="$d/trial.img" of=boot.img bs=1M seek=24 status=none
printf '%s 5\n' "$(md5sum < "$d/trial.img" | cut -d' ' -f1)" > "$d/kernel-trial"
reject() {
	echo "root=test linux_tries=$1 quiet" > cmdline
	if sh confirm.sh; then echo 'unexpected promotion'; exit 1; fi
	[[ -f $d/kernel-trial && ! -e confirmed && ! -e env.log ]]
	[[ $(cat "$d/good-kernel/boot-ml.img") == previous ]]
}
printf '#!/bin/sh\nexit 1\n' > bin/mount
chmod +x bin/mount
cp bin/mount bin/mountpoint
reject 1
cp bin/sync bin/mountpoint
reject 3
reject 4
reject unknown
printf 'broken' > "$d/trial.img"
reject 1
printf 'trial' > "$d/trial.img"
echo 'linux_tries=2' > cmdline
sh confirm.sh
[[ $(cat "$d/good-kernel/boot-ml.img") == trial && ! -e $d/kernel-trial ]]
[[ -f confirmed && $(cat env.log) == 'set env.img linux_tries 0' ]]
rm confirmed env.log
echo 'linux_tries=3' > cmdline
sh confirm.sh
[[ -f confirmed && -f env.log ]]
# a trial with a device tree: kernel and device tree must both match before promotion
rm -f confirmed env.log
printf 'oldtree' > "$d/good-kernel/fire.dtb"
printf 'trial2' > "$d/trial.img"
printf 'newtree' > "$d/trial.dtb"
dd if="$d/trial.img" of=boot.img bs=1M seek=24 conv=notrunc status=none
printf '%s 6 %s 7\n' "$(md5sum < "$d/trial.img" | cut -d' ' -f1)" "$(md5sum < "$d/trial.dtb" | cut -d' ' -f1)" > "$d/kernel-trial"
printf 'oldtree' | dd of=boot.img bs=1M seek=48 conv=notrunc status=none
echo 'linux_tries=1' > cmdline
if sh confirm.sh; then echo 'unexpected promotion with the old device tree'; exit 1; fi
[[ -f $d/kernel-trial && ! -e confirmed && ! -e env.log ]]
[[ $(cat "$d/good-kernel/fire.dtb") == oldtree && $(cat "$d/good-kernel/boot-ml.img") == trial ]]
printf 'newtree' | dd of=boot.img bs=1M seek=48 conv=notrunc status=none
sh confirm.sh
[[ $(cat "$d/good-kernel/boot-ml.img") == trial2 && $(cat "$d/good-kernel/fire.dtb") == newtree ]]
[[ ! -e $d/kernel-trial && ! -e $d/trial.dtb && -f confirmed ]]
# new kernel parameters (jmsc200a-kernel args): kept while a kernel trial fails, confirmed after
# a complete start of the main system
rm -f confirmed env.log
printf 'loglevel=4\n' > "$d/args-trial"
printf 'trial3' > "$d/trial.img"
printf '%s 6\n' "$(md5sum < "$d/trial.img" | cut -d' ' -f1)" > "$d/kernel-trial"
echo 'linux_tries=1 quiet' > cmdline
if sh confirm.sh; then echo 'unexpected promotion of a mismatching trial'; exit 1; fi
[[ -f $d/args-trial && ! -e confirmed ]]
rm -f "$d/kernel-trial" "$d/trial.img"
sh confirm.sh > out
[[ ! -e $d/args-trial && -f confirmed && $(cat env.log) == 'set env.img linux_tries 0' ]]
grep -q 'kernel parameters confirmed' out
echo 'BOOT CONFIRMATION TEST PASS'
