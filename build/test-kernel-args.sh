#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Extra kernel parameters (linux_args) with the real env tool on env image files (no box,
# devices or mounts): jmsc200a-env args-check / set / upgrade-chain, jmsc200a-kernel args and
# the rescue system's jmsc200a-trial-repair.
# (no pipefail: 'cmd | grep -q' must not fail when grep stops reading early)
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
cd "$t"
export PYTHONDONTWRITEBYTECODE=1
gcc -O2 -Wall -Wextra -Werror -std=gnu11 -o env "$repo/tools/jmsc200a-env/jmsc200a-env.c"
PYTHONPATH="$repo/tools/env-reference" python3 - "$t" <<'PY'
from pathlib import Path
import sys
import ubootenv
t = Path(sys.argv[1])
env = dict(bootcmd='run storeboot', active_slot='_a', lock='10100000', storeboot='test',
           common_dtb_load='test', storeargs='test', loadaddr_kernel='0x3080000',
           dtb_mem_addr='0x1000000')
c = ubootenv.build_copy(env, list(env))
(t / 'stock.img').write_bytes((c + c).ljust(8388608, b'\x55'))
PY
echo 'blkdevparts=mmcblk0:8192K@0K(env),65536K@8192K(boot_a)ro,65536K@73728K(boot_b),1024K@139264K(cache)' > parts
ref=$repo/tools/env-reference
python3 -I "$ref/mknative_env.py" stock.img new.img --ml-parts parts >/dev/null
python3 -I "$ref/mknative_env.py" stock.img b3.img --ml-parts parts --beta3-chain >/dev/null
pass=0
ok() { echo "PASS  $*"; pass=$((pass + 1)); }
die() { echo "FAIL  $*"; exit 1; }
md() { md5sum < "$1" | cut -d' ' -f1; }

# 1. args-check: accepted and refused values
for v in '' quiet meson_gx_mmc.no_hs400=1 'meson_gx_mmc.no_hs400=1 quiet loglevel=4' \
	'usbcore.quirks=0bda:8153:k,1234:5678:gki' 'video=HDMI-A-1:1920x1080@60' 'a.b=+1/2@3' \
	"$(printf 'p%d=1 ' $(seq 1 32) | sed 's/ $//')" "x=$(printf '%0254d' 0)"; do
	./env args-check "$v" 2>/dev/null || die "args-check refused '$v'"
done
ok "args-check accepts plain parameters, 32 words, 256 characters"
nl=$'quiet\nboot'; tab=$'quiet\tboot'; cr=$'quiet\r'
for v in 'a;reset' 'a; reset' '${x}' '$x' 'a$(reset)' "$nl" "$tab" "$cr" 'a"b' "a'b" 'a\b' '#x' 'a#b' \
	'a|b' 'a&b' 'a`b`' '{a}' 'a(b)' 'a*' 'a?' 'a[b]' 'a~' 'a<b' 'a>b' 'a!b' 'a%b' 'a^b' 'é=1' \
	' quiet' 'quiet ' 'quiet  boot' '--' '-x' '=x' '.x' '_x' 'root=/dev/sda1' 'ROOT=/dev/sda1' \
	rw ro rootwait init=/bin/sh rdinit=/bin/sh initrd=0x1 console=ttyS1 earlycon panic=0 Panic=0 \
	nowatchdog nosoftlockup softlockup_panic=0 hardlockup-panic=0 sysctl.kernel.panic=0 \
	sysctl.kernel.softlockup_panic=0 mac=00:11:22:33:44:55 blkdevparts=mmcblk0:1K@0K\(x\) \
	jboot=boot_a jroot=cache jkernel=x jshell=1 JSHELL=1 jmsc200a.x=1 linux_tries=1 linux-tries=1 \
	ml_args=x 'if' 'fi' 'then' 'quiet done' "$(printf 'p%d=1 ' $(seq 1 33) | sed 's/ $//')" \
	"x=$(printf '%0255d' 0)"; do
	if ./env args-check "$v" 2>/dev/null; then die "args-check accepted '$v'"; fi
done
ok "args-check refuses shell characters, control bytes, spacing, reserved and recovery parameters, 33 words, 257 characters"
why=$(./env args-check 'quiet jshell=1' 2>&1 || true)
case "$why" in *"'jshell=1' is not allowed"*) ;; *) die "no reason printed: $why" ;; esac
ok "args-check names the refused parameter"

# 2. env set: refused values leave the env untouched; accepted values in both copies
cp new.img dev.img; m=$(md dev.img)
./env set dev.img linux_args 'a;reboot' 2>/dev/null && die "set accepted ';'"
./env set dev.img linux_args 'root=/dev/sda' 2>/dev/null && die "set accepted root="
./env set dev.img linux_next 'rescue;reset' 2>/dev/null && die "set accepted ';' in linux_next"
./env set dev.img linux_next 'a b' 2>/dev/null && die "set accepted a space in linux_next"
[ "$(md dev.img)" = "$m" ] || die "env changed by a refused set"
ok "env set refuses invalid linux_args and linux_* values, nothing written"
./env set dev.img linux_args 'meson_gx_mmc.no_hs400=1 quiet' >/dev/null
[ "$(./env get dev.img linux_args)" = 'meson_gx_mmc.no_hs400=1 quiet' ] || die "value not set"
./env check dev.img | grep -q 'verdict: SAFE' && ./env check dev.img | grep -q 'copies identical: yes' &&
	./env check dev.img | grep -qx 'linux_args: meson_gx_mmc.no_hs400=1 quiet' || die "check after set"
cmp <(tail -c +131073 new.img) <(tail -c +131073 dev.img) || die "bytes after the copies changed"
ok "env set linux_args: both copies, CRC, lock 10100000, rest of the partition unchanged"
./env set dev.img linux_args '' >/dev/null && [ -z "$(./env get dev.img linux_args)" ] || die "clear"
ok "env set linux_args '' clears it"
PYTHONPATH=$ref python3 -I "$ref/ubootenv.py" edit new.img long.img --set "ml_args=$(printf '%01950d' 0)" >/dev/null
why=$(./env set long.img linux_args 'quiet' 2>&1 || true)
case "$why" in *'command line would be too long'*) ;; *) die "length check: $why" ;; esac
ok "env set refuses parameters that would make the kernel command line too long"

# 3. upgrade-chain: only the exact beta3 chain, only mainline_boot
cp b3.img up.img
./env check up.img | grep -q 'not supported by this boot chain' || die "b3 check line"
./env upgrade-chain up.img >/dev/null
[ "$(./env get up.img mainline_boot)" = "$(./env get new.img mainline_boot)" ] || die "upgraded chain differs"
[ "$(diff <(./env dump b3.img) <(./env dump up.img) | grep '^[<>]' | cut -c3- | cut -d= -f1 | LC_ALL=C sort -u)" = mainline_boot ] ||
	die "upgrade changed more than mainline_boot"
./env check up.img | grep -q 'verdict: SAFE' || die "upgraded env not SAFE"
ok "upgrade-chain: beta3 chain -> current chain (only mainline_boot), SAFE"
m=$(md up.img); ./env upgrade-chain up.img | grep -q 'already current' && [ "$(md up.img)" = "$m" ] || die "second upgrade"
ok "upgrade-chain on the current chain: nothing written"
PYTHONPATH=$ref python3 -I "$ref/ubootenv.py" edit b3.img odd.img --set 'mainline_boot=run something' >/dev/null
PYTHONPATH=$ref python3 -I "$ref/ubootenv.py" edit b3.img locked.img --set 'lock=10101000' >/dev/null
for f in odd.img locked.img; do
	m=$(md $f); ./env upgrade-chain $f >/dev/null 2>&1 && die "upgrade-chain accepted $f"
	[ "$(md $f)" = "$m" ] || die "$f changed"
done
ok "upgrade-chain refuses an unknown chain and a locked env, nothing written"

# 4. jmsc200a-kernel args (main system), jmsc200a-trial-repair (rescue system)
mkdir -p bin cache/debian/var/lib/jmsc200a cache/debian/usr/local/sbin
D=$t/cache/debian/var/lib/jmsc200a
# an updated rescue system on cache (jmsc200a-kernel checks it before changing parameters)
cp "$repo/rootfs/jmsc200a-trial-repair.sh" cache/debian/usr/local/sbin/jmsc200a-trial-repair
cp env cache/debian/usr/local/sbin/jmsc200a-env
printf '#!/bin/sh\nexit 0\n' > bin/mountpoint
printf '#!/bin/sh\nexit 0\n' > bin/sleep
printf '#!/bin/sh\necho reboot >> "%s/reboot.log"\n' "$t" > bin/reboot
chmod +x bin/*
export PATH="$t/bin:$PATH"
fix() {
	sed -e "s|/usr/local/sbin/jmsc200a-env|$t/env|g" -e "s|/dev/env|$t/dev.img|g" \
		-e "s|/proc/cmdline|$t/cmdline|g" -e "s|/run/jmsc200a-boot-ok|$t/confirmed|g" \
		-e "s|^CACHE=/mnt/jmsc200a-cache|CACHE=$t/cache|" -e "s|CDIR=/var/lib/jmsc200a|CDIR=$D|" \
		-e 's|^if \[ "$(stat -f -c %T / 2>/dev/null)" = btrfs \]; then MAIN=1; else MAIN=0; fi|MAIN=${TEST_MAIN:-1}|' \
		-e 's|"$(id -u)"|"0"|' -e "s|^D=/var/lib/jmsc200a|D=$D|" -e "s|^LOG=.*|LOG=$t/trial.log|" "$1" > "$2"
}
fix "$repo/rootfs/jmsc200a-kernel.sh" kernel.sh
fix "$repo/rootfs/jmsc200a-trial-repair.sh" repair.sh
grep -q 'MAIN=${TEST_MAIN:-1}' kernel.sh || die "test setup: MAIN not replaced"
K() { sh kernel.sh args "$@"; }
cur() { ./env get dev.img linux_args; }
cp new.img dev.img; echo "console=ttyS0 jboot=boot_b linux_tries=1" > cmdline
K show | grep -q 'kernel parameters (linux_args): (none)' && K show | grep -q 'used by the main system, never by the rescue' || die "show"
ok "args show on a fresh installation"
K add meson_gx_mmc.no_hs400=1 >out 2>&1 && die "change accepted before the boot was confirmed"
[ ! -e "$D/args-trial" ] && [ -z "$(cur)" ] || die "state after refused change"
ok "args refused until the boot is confirmed (jmsc200a-boot-ok)"
touch confirmed
K add meson_gx_mmc.no_hs400=1 > out || { cat out; die "add"; }
[ "$(cur)" = meson_gx_mmc.no_hs400=1 ] && [ "$(cat "$D/args-trial")" = "" ] || die "add state"
grep -q 'restores the previous parameters (none)' out && grep -q 'rescue system never uses them' out || die "add message"
ok "args add: written, previous (none) kept for the rescue system, message explains the fallback"
K add loglevel=4 >/dev/null; K add loglevel=5 >/dev/null
[ "$(cur)" = 'meson_gx_mmc.no_hs400=1 loglevel=5' ] && [ "$(cat "$D/args-trial")" = "" ] || die "add replace: $(cur)"
ok "args add replaces a parameter of the same name; the trial keeps the last confirmed value"
K remove loglevel >/dev/null && [ "$(cur)" = meson_gx_mmc.no_hs400=1 ] || die "remove"
K remove loglevel >/dev/null 2>&1 && die "removed a missing parameter"
K remove meson-gx-mmc.no-hs400 >/dev/null && [ -z "$(cur)" ] || die "remove with - for _"
ok "args remove by name (- and _ alike); missing name refused"
for bad in 'root=/dev/sda1' 'quiet;reboot' 'jshell=1' 'a b'; do
	K add "$bad" >/dev/null 2>&1 && die "add accepted '$bad'"
done
K set 'quiet;reboot' >/dev/null 2>&1 && die "set accepted ;"
[ -z "$(cur)" ] || die "value changed by refused changes"
ok "args add/set refuse invalid parameters, nothing written"
K set 'quiet loglevel=3' >/dev/null && [ "$(cur)" = 'quiet loglevel=3' ] || die "set"
K show | grep -q '^pending: ' && K show | grep -q 'this boot: not in use' || die "show pending"
echo "console=ttyS0 jboot=boot_b linux_tries=1 quiet loglevel=3" > cmdline
K show | grep -q 'this boot: in use' || die "show in use"
ok "args set / show (pending, in use on this boot)"
touch "$D/kernel-trial"
K add x=1 >/dev/null 2>&1 && die "change accepted while a kernel trial is pending"
rm "$D/kernel-trial"
ok "args refused while a trial kernel is pending"

# the main system did not start with them: the rescue system restores the previous ones
sh repair.sh > out 2>&1 || { cat out; die "repair"; }
[ -z "$(cur)" ] && [ ! -e "$D/args-trial" ] && [ "$(./env get dev.img linux_tries)" = 0 ] && grep -q reboot reboot.log || die "repair state"
ok "trial repair: previous parameters restored, counter reset, restart"
rm -f reboot.log
./env set dev.img linux_args 'bad=1' >/dev/null; printf 'quiet;reboot\n' > "$D/args-trial"
sh repair.sh > out 2>&1 && die "repair accepted an invalid previous value"
[ "$(cur)" = bad=1 ] && [ -e "$D/args-trial" ] && [ ! -e reboot.log ] || die "invalid marker state"
ok "trial repair refuses an invalid previous value (checked by jmsc200a-env), no restart"
# the rescue system: an explicit change, no trial
TEST_MAIN=0 sh kernel.sh args clear >/dev/null && [ -z "$(cur)" ] && [ ! -e "$D/args-trial" ] || die "rescue clear"
ok "args in the rescue system: changed directly, pending trial dropped"

# 5. a beta3 installation: refused until 'args enable'
cp b3.img dev.img
K add quiet > out 2>&1 && die "add accepted on the beta3 chain"
grep -q 'jmsc200a-kernel args enable' out || die "no enable hint"
K enable > out || { cat out; die "enable"; }
[ "$(./env get dev.img mainline_boot)" = "$(./env get new.img mainline_boot)" ] || die "enable chain"
K enable | grep -q 'already supported' || die "second enable"
K add quiet >/dev/null && [ "$(cur)" = quiet ] || die "add after enable"
ok "beta3 boot chain: args refused, 'args enable' upgrades it (checked writer), then args work"
cp locked.img dev.img; m=$(md dev.img)
K enable >/dev/null 2>&1 && die "enable on a locked env"
[ "$(md dev.img)" = "$m" ] || die "locked env changed"
ok "args enable refuses an env that is not SAFE, nothing written"
echo "$pass passed"
echo 'KERNEL ARGS TEST PASS'
