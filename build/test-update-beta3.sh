#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# The beta3 -> 0.1.0-beta3.1 update without a box: build-update.sh builds a bundle from a
# synthetic kernel, modules and device tree; its update.sh then runs against a fake beta3
# installation (main tools, a rescue system on cache, a beta3 env image, installed modules).
# Devices, apt, the snapshot and the kernel tool's install step are stand-ins; the env tool,
# check.sh and modcmp.py are the real ones.
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
cd "$t"
export PYTHONDONTWRITEBYTECODE=1
REL=7.3.9-jmsc200a-b3 VER=0.1.0-beta3.1
pass=0
ok() { echo "PASS  $*"; pass=$((pass + 1)); }
die() { echo "FAIL  $*"; [ ! -f out ] || tail -15 out | sed 's/^/      /'; exit 1; }

# ---- inputs: kernel, device tree, modules (installed = same code, other build-id) ----
mkdir -p k ir tools
{ printf 'Linux version %s (test) #1 SMP PREEMPT\n' "$REL"; head -c 20000 /dev/urandom; } | gzip -9 > k/Image.gz
echo init > ir/init
python3 -I "$repo/build/mkbootv2.py" cpio ir ir.cpio.gz >/dev/null
python3 -I "$repo/build/mkbootv2.py" image k/Image.gz ir.cpio.gz boot-ml.img >/dev/null
mkdtb() { { printf '\320\015\376\355'; printf 'jio,jmsc200a %s' "$2"; head -c 900 /dev/zero; } > "$1"; }
mkdtb k/fire.dtb new
mkmods() { # DIR BUILD_ID_SEED
	local d=$1/$REL n
	mkdir -p "$d/kernel/drivers"
	for n in aml-vdec-drv gpio_keys_polled dm-mod dwc3-meson-g12a dwc2 libcomposite usb_f_ncm usb_f_acm; do
		printf 'const char m[] __attribute__((section(".modinfo"))) = "vermagic=%s SMP mod_unload aarch64";\nint f(void){return %d;}\n' \
			"$REL" "${#n}" > m.c
		gcc -c -O2 -o m.o m.c
		head -c 20 /dev/urandom > bid
		printf '%s' "$2" >> bid
		objcopy --add-section .note.gnu.build-id=bid --set-section-flags .note.gnu.build-id=alloc,readonly m.o "$d/kernel/drivers/$n.ko"
	done
	(cd "$d" && find kernel -name '*.ko' | sort > modules.order)
	echo kernel/drivers/mmc/host/meson-gx-mmc.ko > "$d/modules.builtin"
	printf 'meson_gx_mmc.file=drivers/mmc/host/meson-gx-mmc\0' > "$d/modules.builtin.modinfo"
}
mkmods newmods n; mkmods oldmods o
printf 'meson_gx_mmc.parm=no_hs400:Never use HS400\0' >> "newmods/$REL/modules.builtin.modinfo"
tar -C newmods -czf "k/modules-$REL.tar.gz" "$REL"
aarch64-linux-gnu-gcc -O2 -static -s -Wall -Wextra -Werror -std=gnu11 -o tools/jmsc200a-env "$repo/tools/jmsc200a-env/jmsc200a-env.c"
gcc -O2 -Wall -Wextra -Werror -std=gnu11 -o env "$repo/tools/jmsc200a-env/jmsc200a-env.c"

# ---- the bundle, built by build-update.sh ----
TOOLS_DIR=$t/tools bash "$repo/build/build-update.sh" "$VER" k boot-ml.img dist > out 2>&1 || die "build-update.sh"
tar -xzf "dist/jmsc200a-linux-update-$VER.tar.gz"
b=$t/jmsc200a-linux-update-$VER
[ "$(cd "$b" && find . -type f | sort | tr '\n' ' ')" = "./README.txt ./RELEASE ./SHA256SUMS ./VERSION ./box/jmsc200a-autoinstall ./box/jmsc200a-boot-ok ./box/jmsc200a-emmc-id ./box/jmsc200a-env ./box/jmsc200a-kernel ./box/jmsc200a-debug ./box/jmsc200a-trial-repair ./boot-ml.img ./check.sh ./fire.dtb ./modcmp.py ./modules-$REL.tar.gz ./update.sh " ] ||
	[ "$(cd "$b" && find . -type f | LC_ALL=C sort | tr '\n' ' ')" = "./README.txt ./RELEASE ./SHA256SUMS ./VERSION ./boot-ml.img ./box/jmsc200a-autoinstall ./box/jmsc200a-boot-ok ./box/jmsc200a-debug ./box/jmsc200a-emmc-id ./box/jmsc200a-env ./box/jmsc200a-kernel ./box/jmsc200a-trial-repair ./check.sh ./fire.dtb ./modcmp.py ./modules-$REL.tar.gz ./update.sh " ] ||
	die "bundle contents: $(cd "$b" && find . -type f | LC_ALL=C sort | tr '\n' ' ')"
(cd "$b" && sha256sum -c --quiet SHA256SUMS) || die "bundle checksums"
cmp -s "$b/update.sh" <(sed 's/\r$//' "$repo/rootfs/jmsc200a-update-beta3.sh") && cmp -s "$b/fire.dtb" k/fire.dtb &&
	cmp -s "$b/box/jmsc200a-env" tools/jmsc200a-env && cmp -s "$b/box/jmsc200a-kernel" <(sed 's/\r$//' "$repo/rootfs/jmsc200a-kernel.sh") ||
	die "bundle files differ from their sources"
ok "build-update.sh $VER: bundle with kernel, device tree, modules, update.sh, modcmp.py and the box tools"
# reproducible: a second build (other file times, other temp dir) gives the same bytes
sleep 1.1
TOOLS_DIR=$t/tools bash "$repo/build/build-update.sh" "$VER" k boot-ml.img dist2 > out 2>&1 || die "build-update.sh (2)"
cmp -s "dist/jmsc200a-linux-update-$VER.tar.gz" "dist2/jmsc200a-linux-update-$VER.tar.gz" ||
	die "two builds of the bundle differ"
[ "$(tar -tvzf "dist/jmsc200a-linux-update-$VER.tar.gz" | awk '{print $2}' | sort -u)" = 0/0 ] || die "bundle owner"
TOOLS_DIR=$t/tools SOURCE_DATE_EPOCH=1767052800 bash "$repo/build/build-update.sh" "$VER" k boot-ml.img dist3 > out 2>&1 || die "build-update.sh (3)"
TZ=UTC tar -tvzf "dist3/jmsc200a-linux-update-$VER.tar.gz" --full-time | awk '{print $4}' | sort -u | grep -qx 2025-12-30 ||
	die "SOURCE_DATE_EPOCH not used"
ok "build-update.sh: reproducible bundle (two builds byte-identical, owner 0/0, SOURCE_DATE_EPOCH honoured)"
# the box side of this test runs on this PC: the env tool for this architecture
cp env "$b/box/jmsc200a-env"
(cd "$b" && grep -v '  box/jmsc200a-env$' SHA256SUMS > s && sha256sum box/jmsc200a-env >> s && mv s SHA256SUMS)

# ---- a fake beta3 installation ----
R=$t/root; C=$t/cache/debian
mkbox() {
	rm -rf "$R" "$t/cache" "$t/state"
	mkdir -p "$R/usr/local/sbin" "$R/var/lib/jmsc200a" "$R/lib/modules" "$R/usr/lib/firmware" "$R/var/lib/dpkg/info" \
		"$C/sbin" "$C/usr/local/sbin" "$C/var/lib/jmsc200a/good-kernel" "$t/state" "$t/bin"
	for n in env kernel boot-ok; do printf '#!/bin/sh\necho beta3 %s\n' "$n" > "$R/usr/local/sbin/jmsc200a-$n"; done
	for n in env kernel trial-repair debug autoinstall; do printf '#!/bin/sh\necho beta3 rescue %s\n' "$n" > "$C/usr/local/sbin/jmsc200a-$n"; done
	chmod 755 "$R"/usr/local/sbin/* "$C"/usr/local/sbin/*
	: > "$C/sbin/init"; chmod 755 "$C/sbin/init"
	cp -a "oldmods/$REL" "$R/lib/modules/"
	# the rescue tree: merged /usr (lib -> usr/lib), its own copy of the modules
	mkdir -p "$C/usr/lib/modules"; ln -s usr/lib "$C/lib"; cp -a "oldmods/$REL" "$C/usr/lib/modules/"
	printf 'older kernel' > "$C/var/lib/jmsc200a/good-kernel/boot-ml.img"
	mkdtb "$C/var/lib/jmsc200a/good-kernel/fire.dtb" old
	cp b3env.img "$t/dev-env"; : > "$t/bootdev"; : > "$t/cachedev"; : > "$t/bootok"
}
PYTHONPATH="$repo/tools/env-reference" python3 - <<'PY'
import ubootenv
env = dict(bootcmd='run storeboot', active_slot='_a', lock='10100000', storeboot='test',
           common_dtb_load='test', storeargs='test', loadaddr_kernel='0x3080000', dtb_mem_addr='0x1000000')
c = ubootenv.build_copy(env, list(env))
open('stock.img', 'wb').write((c + c).ljust(8388608, b'\x55'))
PY
echo 'blkdevparts=mmcblk0:8192K@0K(env),65536K@8192K(boot_a)ro,65536K@73728K(boot_b),1024K@139264K(cache)' > parts
python3 -I "$repo/tools/env-reference/mknative_env.py" stock.img b3env.img --ml-parts parts --beta3-chain >/dev/null
# stand-ins: uname, mountpoint/umount, snapshot, apt, dpkg-query, kernel tool (status/install)
cat > stubs.sh <<EOF
mkdir -p "$t/bin"
printf '#!/bin/sh\necho "\${TEST_RUN:-$REL}"\n' > "$t/bin/uname"
printf '#!/bin/sh\nexit 0\n' > "$t/bin/mountpoint"; cp "$t/bin/mountpoint" "$t/bin/umount"
printf '#!/bin/sh\necho "snapshot \$*" >> "$t/state/log"\n' > "$t/bin/jmsc200a-snapshot"
cat > "$t/bin/apt-get" <<'A'
#!/bin/sh
echo "apt-get \$*" >> "$t/state/log"
[ "\$1" = update ] && exit 0
mkdir -p "$R/usr/lib/firmware/rtw88" "$R/usr/lib/firmware/rtl_bt"
for f in rtw88/rtw8822c_fw.bin rtl_bt/rtl8822cs_fw.bin rtl_bt/rtl8822cs_config.bin; do
	: > "$R/usr/lib/firmware/\$f"; echo "/usr/lib/firmware/\$f" >> "$R/var/lib/dpkg/info/firmware-realtek.list"
done
: > "$t/state/fwr"
A
printf '#!/bin/sh\necho "firmware-realtek:"; echo "  Candidate: \${TEST_CAND:-20250410-2}"\n' > "$t/bin/apt-cache"
printf '#!/bin/sh\ncase "\$*" in *Status*) [ -e "$t/state/fwr" ] && echo installed ;; *) echo 20250410-2 ;; esac\n' > "$t/bin/dpkg-query"
cat > "$t/bin/kstub" <<'K'
#!/bin/sh
case "\$1" in
status) echo "trial kernel: \${TEST_TRIAL:-none}" ;;
install) echo "kernel install \$2 \$3" >> "$t/state/log"; cp "\$2" "$C/var/lib/jmsc200a/good-kernel/boot-ml.img"; cp "\$3" "$C/var/lib/jmsc200a/good-kernel/fire.dtb" ;;
esac
K
chmod +x "$t/bin/"*
EOF
sh stubs.sh
sed -e "s|^export PATH=|export PATH=$t/bin:|" -e "s|^SBIN=.*|SBIN=/usr/local/sbin|" \
	-e "s|^CACHE=.*|CACHE=$t/cache|" -e "s|^CDEV=.*|CDEV=$t/cachedev|" -e "s|^ENVDEV=.*|ENVDEV=$t/dev-env|" \
	-e "s|^BOOTDEV=.*|BOOTDEV=$t/bootdev|" -e "s|^BOOTOK=.*|BOOTOK=$t/bootok|" \
	-e "s|^LOG=.*|LOG=$t/update.log|" -e "s|^LOCK=.*|LOCK=$t/update.lock|" -e "s|^MAINROOT=.*|MAINROOT=$R|" \
	-e 's|\$(stat -f -c %T /) == btrfs|btrfs == btrfs|' -e 's|-b \$BOOTDEV|-e $BOOTDEV|' -e 's|-b \$CDEV|-e $CDEV|' \
	-e "s|-x \$SBIN/jmsc200a-kernel ]]|-x $R\$SBIN/jmsc200a-kernel ]]|" \
	-e "s|\"\$SBIN/jmsc200a-kernel\" status|\"$t/bin/kstub\" status|" -e "s|\"\$SBIN/jmsc200a-kernel\" install|\"$t/bin/kstub\" install|" \
	-e "s|\"\$SBIN/jmsc200a-snapshot\"|\"$t/bin/jmsc200a-snapshot\"|" "$b/update.sh" > "$b/update-test.sh"
grep -q "btrfs == btrfs" "$b/update-test.sh" && grep -q "kstub\" install" "$b/update-test.sh" && grep -q "^MAINROOT=$R" "$b/update-test.sh" ||
	die "test setup: update.sh not adapted"
U() { bash "$b/update-test.sh" "$@" "$b" > out 2>&1; }
tree() { (cd "$t" && find root cache dev-env -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum); }
same() { cmp -s "$b/box/jmsc200a-$1" "$2"; }

# 1. check only
mkbox; before=$(tree)
U --check || die "--check"
grep -q 'checks passed' out && grep -q 'check only: nothing was changed' out && grep -q 'kernel and device tree: install as a trial' out &&
	grep -q 'firmware-realtek: install with apt' out || die "--check output"
[ "$(tree)" = "$before" ] && [ ! -e "$t/state/log" ] || die "--check changed something"
ok "--check: all checks pass, plan printed (firmware, 6 rescue + 4 main tools, kernel trial), nothing changed"

# 2. the update
U || die "update"
grep -q 'snapshot before-update' "$t/state/log" && grep -q 'apt-get -y --no-install-recommends install firmware-realtek' "$t/state/log" ||
	die "snapshot/apt"
for n in env kernel trial-repair debug autoinstall emmc-id; do same "$n" "$C/usr/local/sbin/jmsc200a-$n" || die "rescue $n"; done
for n in env kernel boot-ok emmc-id; do same "$n" "$R/usr/local/sbin/jmsc200a-$n" || die "main $n"; done
grep -q 'beta3 rescue debug' "$C/var/lib/jmsc200a/update-backup-$VER/jmsc200a-debug" && [ -e "$C/var/lib/jmsc200a/update-backup-$VER/jmsc200a-emmc-id.absent" ] &&
	grep -q 'beta3 boot-ok' "$R/var/lib/jmsc200a/update-backup-$VER/jmsc200a-boot-ok" || die "backups"
grep -q "kernel install $b/boot-ml.img $b/fire.dtb" "$t/state/log" || die "kernel trial"
cmp -s "$t/dev-env" b3env.img || die "the env was written"
diff -r "oldmods/$REL" "$R/lib/modules/$REL" >/dev/null || die "the installed modules changed"
grep -q 'restart with: sudo reboot' out || grep -q 'Restart with: sudo reboot' out || die "restart message"
ok "update: snapshot, firmware-realtek, rescue tools then main tools (backups kept), kernel + device tree trial; env and modules untouched"
pos() { grep -n "$1" out | head -1 | cut -d: -f1; }
[ "$(pos 'rescue system.s tools (cache)')" -lt "$(pos 'main system.s tools:')" ] || die "order"
ok "rescue system updated before the main system"

# 3. again: everything current, the original backups stay
U || die "second run"
grep -q 'already up to date' out && [ "$(grep -c 'kernel install' "$t/state/log")" = 1 ] && [ "$(grep -c snapshot "$t/state/log")" = 1 ] ||
	die "second run did something"
grep -q 'beta3 rescue debug' "$C/var/lib/jmsc200a/update-backup-$VER/jmsc200a-debug" || die "backup overwritten"
ok "second run: already up to date, no snapshot, nothing installed, original backups kept"
# the kernel already current, the tools not (a box that got this kernel for testing): tools only
for n in emmc-id env kernel boot-ok; do printf '#!/bin/sh\necho beta3 %s\n' "$n" > "$R/usr/local/sbin/jmsc200a-$n"; done
U || die "tools-only run"
grep -q 'kernel was already current, no restart needed' out && [ "$(grep -c 'kernel install' "$t/state/log")" = 1 ] &&
	same kernel "$R/usr/local/sbin/jmsc200a-kernel" || die "tools-only run state"
ok "kernel already the good kernel (Box 2 case), tools older: tools updated, kernel not installed again"

# 4. restore the rescue system's tools
./env set "$t/dev-env" linux_args quiet >/dev/null
U --restore-rescue && die "restore accepted with kernel parameters set"
grep -q 'kernel parameters are set' out || die "restore refusal message"
./env set "$t/dev-env" linux_args '' >/dev/null
U --restore-rescue || die "restore"
grep -q 'beta3 rescue debug' "$C/usr/local/sbin/jmsc200a-debug" && [ ! -e "$C/usr/local/sbin/jmsc200a-emmc-id" ] &&
	[ ! -e "$C/var/lib/jmsc200a/update-backup-$VER" ] || die "restore state"
ok "--restore-rescue: refused while kernel parameters are set; then previous rescue tools back, new file removed"

# 5. refusals before any change
refuse() { # WHY PATTERN [setup...]
	local why=$1 pat=$2; shift 2
	mkbox; "$@"; before=$(tree)
	U && die "$why: accepted"
	grep -q "$pat" out || die "$why: message"
	[ "$(tree)" = "$before" ] && [ ! -e "$t/state/log" ] || die "$why: changed something"
}
refuse "beta2" "this is a beta2 installation" export TEST_RUN=7.3.9-jmsc200a; unset TEST_RUN
refuse "other kernel" "expected a beta3 installation" export TEST_RUN=7.3.9-other; unset TEST_RUN
refuse "trial pending" "a trial kernel is pending" export TEST_TRIAL=pending; unset TEST_TRIAL
refuse "parameters pending" "new kernel parameters are pending" touch "$C/var/lib/jmsc200a/args-trial"
refuse "boot not confirmed" "boot not confirmed" rm "$t/bootok"
refuse "modules differ" "not the same code" sh -c "printf x >> '$R/lib/modules/$REL/kernel/drivers/dwc2.ko'"
refuse "module missing" "not the same code" rm "$R/lib/modules/$REL/kernel/drivers/dm-mod.ko"
refuse "rescue modules differ" "not the same code as the rescue system" rm "$C/usr/lib/modules/$REL/kernel/drivers/dwc2.ko"
refuse "no rescue system" "not a beta3 rescue system" rm "$C/usr/local/sbin/jmsc200a-trial-repair"
PYTHONPATH="$repo/tools/env-reference" python3 -I "$repo/tools/env-reference/ubootenv.py" edit b3env.img unpaired.img \
	--set 'mainline_boot=store read ${dtb_mem_addr} boot_b 0x3000000 0x40000' >/dev/null
PYTHONPATH="$repo/tools/env-reference" python3 -I "$repo/tools/env-reference/ubootenv.py" edit b3env.img locked.img --set lock=10101000 >/dev/null
refuse "beta2 boot chain" "boot settings older than beta3" cp unpaired.img "$t/dev-env"
refuse "locked env" "not in a safe state" cp locked.img "$t/dev-env"
ok "refused, nothing changed: beta2/other kernel, pending trial or parameters, unconfirmed boot, different or missing modules (main or rescue), no rescue tools, beta2 chain, unsafe env"
cp "$b/box/jmsc200a-kernel" kernel.keep; printf '#' >> "$b/box/jmsc200a-kernel"
refuse "damaged bundle" "bundle files are damaged" true
cp kernel.keep "$b/box/jmsc200a-kernel"
ok "damaged bundle refused (SHA256SUMS)"

# 6. apt offers no firmware-realtek: stops after the snapshot, before any tool or the kernel
mkbox
TEST_CAND='(none)' U && die "update without a firmware-realtek candidate accepted"
grep -q 'apt offers no firmware-realtek (no Internet' out && ! grep -q 'install firmware-realtek' "$t/state/log" || die "no-candidate message"
grep -q 'beta3 rescue env' "$C/usr/local/sbin/jmsc200a-env" && grep -q 'beta3 kernel' "$R/usr/local/sbin/jmsc200a-kernel" &&
	! grep -q 'kernel install' "$t/state/log" || die "changed after the apt failure"
ok "no firmware-realtek from apt (sources without non-free-firmware): stops, tools and kernel untouched"

# 7. a failure while replacing the rescue tools: everything put back, main untouched
mkbox
printf '#!/bin/sh\nfor a; do case "$a" in *jmsc200a-debug.new) exit 1 ;; esac; done\nexec /usr/bin/install "$@"\n' > "$t/bin/install"; chmod +x "$t/bin/install"
U && die "update with a failing install accepted"
rm "$t/bin/install"
grep -q 'previous versions restored' out || die "failure message"
for n in env kernel trial-repair; do grep -q "beta3 rescue $n" "$C/usr/local/sbin/jmsc200a-$n" || die "rescue $n not restored"; done
grep -q 'beta3 kernel' "$R/usr/local/sbin/jmsc200a-kernel" && ! grep -q 'kernel install' "$t/state/log" || die "main touched after rescue failure"
ok "failure during the rescue tools: previous versions restored, main system and kernel untouched"

# 8. jmsc200a-kernel: kernel parameters need an updated rescue system
mkdir -p kt/cache/debian/usr/local/sbin kt/cache/debian/var/lib/jmsc200a
sed -e "s|/usr/local/sbin/jmsc200a-env|$t/env|g" -e "s|/dev/env|$t/kt/dev.img|g" -e "s|/proc/cmdline|$t/kt/cmdline|g" \
	-e "s|/run/jmsc200a-boot-ok|$t/bootok|g" -e "s|^CACHE=/mnt/jmsc200a-cache|CACHE=$t/kt/cache|" \
	-e 's|^if \[ "$(stat -f -c %T / 2>/dev/null)" = btrfs \]; then MAIN=1; else MAIN=0; fi|MAIN=1|' -e 's|"$(id -u)"|"0"|' \
	"$repo/rootfs/jmsc200a-kernel.sh" > kt/kernel.sh
python3 -I "$repo/tools/env-reference/mknative_env.py" stock.img kt/dev.img --ml-parts parts >/dev/null
echo 'linux_tries=1' > kt/cmdline; : > "$t/bootok"
printf '#!/bin/sh\necho beta3\n' > kt/cache/debian/usr/local/sbin/jmsc200a-trial-repair
cp "$t/env" kt/cache/debian/usr/local/sbin/jmsc200a-env
PATH="$t/bin:$PATH" sh kt/kernel.sh args add quiet > out 2>&1 && die "parameters accepted with a beta3 rescue system"
grep -q 'cannot restore kernel parameters' out && [ -z "$(./env get kt/dev.img linux_args)" ] || die "gate message/state"
PATH="$t/bin:$PATH" sh kt/kernel.sh args show | grep -q 'rescue system: cannot restore' || die "show without an updated rescue"
cp "$repo/rootfs/jmsc200a-trial-repair.sh" kt/cache/debian/usr/local/sbin/jmsc200a-trial-repair
PATH="$t/bin:$PATH" sh kt/kernel.sh args add quiet > out 2>&1 && [ "$(./env get kt/dev.img linux_args)" = quiet ] || die "parameters after the rescue update"
ok "jmsc200a-kernel args: refused until the rescue system knows kernel parameters, accepted after"
echo "$pass passed"
echo 'UPDATE BETA3 TEST PASS'
