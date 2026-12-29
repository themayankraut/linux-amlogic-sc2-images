#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Update an installed beta3 system (server or Desktop) to this release. In the update bundle
# this is update.sh:
#   sudo ./update.sh --check            check everything, change nothing
#   sudo ./update.sh                    update
#   sudo ./update.sh --restore-rescue   put the rescue system's previous tools back
# Steps, in this order, each checked; the boot settings (env) are never written here:
#   1. before-update snapshot of the system
#   2. Debian's firmware-realtek (apt; RTL8822CS Wi-Fi and Bluetooth)
#   3. the rescue system's tools on cache (env tool, jmsc200a-kernel, trial repair, diagnostics,
#      installer stage 2, eMMC identity); previous versions kept on cache
#   4. the main system's tools (env tool, jmsc200a-kernel, boot confirmation, eMMC identity);
#      previous versions kept, and in the snapshot
#   5. the kernel and its device tree as a trial (jmsc200a-kernel install), unless they are
#      already the good kernel
# The rescue system is updated before the main system: whenever the main system can set kernel
# parameters, the rescue system can restore them after a failed start. Setting them stays a
# separate, explicit step (jmsc200a-kernel args enable / add).
# The kernel keeps its release name and its modules (the fallback kernel uses them too):
# modcmp.py must find the bundle's modules to be the same code as the installed ones.
set -euo pipefail
export PATH=/usr/local/sbin:/usr/sbin:/sbin:/usr/local/bin:/usr/bin:/bin LC_ALL=C
umask 022
SBIN=/usr/local/sbin
MAINROOT=	# the main system's root directory, as a prefix (empty: /)
CACHE=/mnt/jmsc200a-cache
CDEV=/dev/cache
ENVDEV=/dev/env
BOOTDEV=/dev/jmsc200a-boot
MODS=$MAINROOT/lib/modules
BOOTOK=/run/jmsc200a-boot-ok
LOG=/var/log/jmsc200a-update.log
LOCK=/run/jmsc200a-update.lock
MAINBAK=$MAINROOT/var/lib/jmsc200a
# (emmc-id first: the new debug and autoinstall call it)
RESCUE_TOOLS="emmc-id env kernel trial-repair debug autoinstall"
MAIN_TOOLS="emmc-id env kernel boot-ok"
die() { echo "ERROR: $*" >&2; exit 1; }
mode=update
case "${1:-}" in
--check) mode=check; shift ;;
--restore-rescue) mode=restore; shift ;;
esac
(( $# <= 1 && EUID == 0 )) || die "usage: sudo $0 [--check | --restore-rescue] [BUNDLE_DIR]"
cd "${1:-$(dirname "$0")}"
B=$PWD
[[ $(stat -f -c %T /) == btrfs && -b $BOOTDEV && -b $CDEV && -e $ENVDEV && -x $SBIN/jmsc200a-kernel ]] ||
	die "run this on the installed JMSC200A system (the main system, not the rescue system)"
[[ -f $BOOTOK ]] || die "boot not confirmed; wait two minutes and retry"
exec 9>"$LOCK"
flock -n 9 || die "another update is running"
exec > >(tee -a "$LOG") 2>&1
echo "=== JMSC200A update to $(cat VERSION 2>/dev/null || echo '?') ($mode) $(date -Is) ==="
sha256sum -c --quiet --strict SHA256SUMS || die "bundle files are damaged"
VER=$(cat VERSION)
REL=$(cat RELEASE)
[[ $VER =~ ^[0-9A-Za-z.-]+$ && $REL =~ ^[0-9A-Za-z.+_-]+$ ]] || die "invalid version or release"
listed() { [[ -f $1 && ! -L $1 ]] && grep -Fxq "  $1" < <(cut -c65- SHA256SUMS); }
for f in boot-ml.img fire.dtb "modules-$REL.tar.gz" RELEASE VERSION update.sh check.sh modcmp.py; do
	listed "$f" || die "missing or unchecked bundle file: $f"
done
for n in $RESCUE_TOOLS $MAIN_TOOLS; do listed "box/jmsc200a-$n" || die "missing or unchecked bundle file: box/jmsc200a-$n"; done
E=$B/box/jmsc200a-env	# reads the boot settings (read-only commands only)
"$E" args-check quiet >/dev/null || die "the bundle's env tool does not run on this box"

mounted=no
stage=
finish() {
	rc=$?
	trap - EXIT
	set +e
	[[ -z $stage ]] || rm -rf "$stage"
	[[ $mounted == no ]] || umount "$CACHE"
	echo "update.sh exit $rc ($(date -Is))"
	exit "$rc"
}
trap finish EXIT
mkdir -p "$CACHE"
if ! mountpoint -q "$CACHE"; then
	if [[ $mode == check ]]; then o=ro; else o=rw; fi
	mount -t ext4 -o "$o,noatime" "$CDEV" "$CACHE" || die "cannot mount the cache partition"
	mounted=yes
fi
C=$CACHE/debian
CDIR=$C/var/lib/jmsc200a
RBAK=$CDIR/update-backup-$VER
[[ -x $C/sbin/init && -d $CDIR ]] || die "no rescue system on the cache partition"

# ---- put the rescue system's previous tools back ----
if [[ $mode == restore ]]; then
	[[ -d $RBAK ]] || die "no backup of the rescue system's tools ($RBAK)"
	[[ ! -e $CDIR/args-trial ]] || die "new kernel parameters are pending; restart and let them be confirmed first"
	args=$("$E" get "$ENVDEV" linux_args 2>/dev/null || true)
	[[ -z $args ]] || die "kernel parameters are set ($args): the previous rescue system cannot restore them; clear them first (sudo jmsc200a-kernel args clear)"
	for n in $RESCUE_TOOLS; do
		dst=$C$SBIN/jmsc200a-$n
		if [[ -f $RBAK/jmsc200a-$n ]]; then
			install -m 755 "$RBAK/jmsc200a-$n" "$dst.new" && sync && mv -f "$dst.new" "$dst" || die "cannot restore $dst"
			echo "restored $dst"
		elif [[ -e $RBAK/jmsc200a-$n.absent ]]; then
			rm -f "$dst"; echo "removed $dst (new in $VER)"
		fi
	done
	sync
	rm -rf "$RBAK"
	echo "The rescue system's tools are back to the version before the update."
	echo "Kernel parameters cannot be changed until the rescue system is updated again."
	exit 0
fi

# ---- checks (nothing is changed before all of them pass) ----
RUN=$(uname -r)
case "$RUN" in
"$REL") ;;
7.3.9-jmsc200a) die "this is a beta2 installation: install $VER with the installer (fresh installation, docs/UPDATES.md)" ;;
*) die "expected a beta3 installation (kernel $REL), running $RUN" ;;
esac
out=$("$E" check "$ENVDEV") || { echo "$out"; die "the boot settings are not in a safe state"; }
grep -qx 'verdict: SAFE' <<<"$out" || die "the boot settings are not in a safe state"
chain=$("$E" get "$ENVDEV" mainline_boot) || die "no Linux boot chain in the boot settings"
[[ $chain == *'${linux_dtb}'* ]] || die "boot settings older than beta3 (one device tree for all kernels): install $VER with the installer"
status=$("$SBIN/jmsc200a-kernel" status) || die "cannot read the kernel status"
grep -qx 'trial kernel: none' <<<"$status" || die "a trial kernel is pending; restart and let it be confirmed first"
[[ ! -e $CDIR/args-trial ]] || die "new kernel parameters are pending; restart and let them be confirmed first"
good=$CDIR/good-kernel
[[ -f $good/boot-ml.img && -f $good/fire.dtb ]] || die "no good kernel and device tree recorded on cache"
for n in env kernel trial-repair debug autoinstall; do
	[[ -f $C$SBIN/jmsc200a-$n ]] || die "the rescue system has no $SBIN/jmsc200a-$n: not a beta3 rescue system"
done
stage=$(mktemp -d /var/tmp/jmsc200a-update.XXXXXXXX)
bash check.sh "$stage" || die "the bundle's kernel or modules are invalid"
echo "modules: comparing the bundle's modules with the installed ones ($MODS/$REL)"
python3 -I modcmp.py "$stage/$REL" "$MODS/$REL" ||
	die "the bundle's modules are not the same code as the installed ones; this kernel cannot be installed as an update (install $VER with the installer)"
# the rescue system starts the same kernel with its own copy of the modules
rmods=$C/lib/modules
[[ ! -L $C/lib ]] || rmods=$C/usr/lib/modules
echo "modules: comparing the bundle's modules with the rescue system's ($rmods/$REL)"
python3 -I modcmp.py "$stage/$REL" "$rmods/$REL" >/dev/null ||
	die "the bundle's modules are not the same code as the rescue system's; this kernel cannot be installed as an update (install $VER with the installer)"
dsz=$(stat -c %s fire.dtb)
(( dsz > 64 && dsz <= 262144 )) && [[ $(od -An -tx1 -N4 fire.dtb | tr -d ' \n') == d00dfeed ]] &&
	grep -aq 'jio,jmsc200a' fire.dtb || die "the bundle's device tree is invalid"
(( $(df -Pk / | awk 'NR == 2 {print $4}') > 102400 )) || die "less than 100 MB free on the system"
(( $(df -Pk "$CACHE" | awk 'NR == 2 {print $4}') > 4096 )) || die "less than 4 MB free on the cache partition"
md() { md5sum < "$1" | cut -d' ' -f1; }
if [[ $(md boot-ml.img) == "$(md "$good/boot-ml.img")" && $(md fire.dtb) == "$(md "$good/fire.dtb")" ]]; then
	kernel=current
else
	kernel=trial
fi
fwr=no
[[ $(dpkg-query -W -f='${db:Status-Status}' firmware-realtek 2>/dev/null) == installed ]] && fwr=yes
echo "checks passed. Plan:"
echo "  firmware-realtek: $([[ $fwr == yes ]] && echo 'already installed' || echo 'install with apt (needs Internet)')"
todo=0
[[ $fwr == yes && $kernel == current ]] || todo=1
for n in $RESCUE_TOOLS; do cmp -s "box/jmsc200a-$n" "$C$SBIN/jmsc200a-$n" && s=current || { s=replace; todo=1; }; echo "  rescue $SBIN/jmsc200a-$n: $s"; done
for n in $MAIN_TOOLS; do cmp -s "box/jmsc200a-$n" "$MAINROOT$SBIN/jmsc200a-$n" && s=current || { s=replace; todo=1; }; echo "  main $SBIN/jmsc200a-$n: $s"; done
if [[ $kernel == current ]]; then
	echo "  kernel and device tree: already the good kernel ($(md boot-ml.img), $(md fire.dtb)); not installed again"
else
	echo "  kernel and device tree: install as a trial ($(md boot-ml.img), $(md fire.dtb)); restart afterwards"
fi
echo "  boot settings: not changed (kernel parameters: 'sudo jmsc200a-kernel args enable' afterwards, once)"
if [[ $mode == check ]]; then
	echo "check only: nothing was changed"
	exit 0
fi
if (( todo == 0 )); then
	echo "This box is already up to date ($VER); nothing to do."
	exit 0
fi

# ---- update ----
"$SBIN/jmsc200a-snapshot" before-update || die "before-update snapshot failed"
if [[ $fwr == no ]]; then
	apt-get update || die "apt-get update failed (Internet?); nothing else was changed"
	cand=$(apt-cache policy firmware-realtek | awk '$1 == "Candidate:" {print $2}')
	[[ -n $cand && $cand != '(none)' ]] ||
		die "apt offers no firmware-realtek (no Internet, or Debian's non-free-firmware component missing from /etc/apt/sources.list); nothing else was changed"
	DEBIAN_FRONTEND=noninteractive apt-get -y --no-install-recommends install firmware-realtek ||
		die "installing firmware-realtek failed (Internet?); nothing else was changed"
fi
for f in rtw88/rtw8822c_fw.bin rtl_bt/rtl8822cs_fw.bin rtl_bt/rtl8822cs_config.bin; do
	[[ -f $MAINROOT/usr/lib/firmware/$f ]] && grep -qx "/usr/lib/firmware/$f" "$MAINROOT/var/lib/dpkg/info/firmware-realtek.list" ||
		die "firmware-realtek does not provide $f"
done
echo "firmware-realtek: installed ($(dpkg-query -W -f='${Version}' firmware-realtek))"

# Replace ROOT/usr/local/sbin/jmsc200a-NAME for each NAME by the bundle's box/jmsc200a-NAME.
# The version before the first update stays in BACKUP (NAME.absent: there was none); a failure
# puts back everything this call replaced.
replace_tools() { # ROOT BACKUP NAMES...
	local root=$1 bak=$2 n dst failed=
	local -a did=()
	shift 2
	mkdir -p "$bak" || return 1
	for n in "$@"; do
		dst=$root$SBIN/jmsc200a-$n
		if [[ -f $dst ]] && cmp -s "box/jmsc200a-$n" "$dst"; then echo "  $dst: already current"; continue; fi
		if [[ ! -e $bak/jmsc200a-$n && ! -e $bak/jmsc200a-$n.absent ]]; then
			if [[ -e $dst ]]; then
				cp -a "$dst" "$bak/jmsc200a-$n" && cmp -s "$dst" "$bak/jmsc200a-$n" || { failed=$n; break; }
			else
				: > "$bak/jmsc200a-$n.absent" || { failed=$n; break; }
			fi
			sync
		fi
		did+=("$n")
		if ! { install -m 755 "box/jmsc200a-$n" "$dst.new" && sync && cmp -s "box/jmsc200a-$n" "$dst.new" &&
		       mv -f "$dst.new" "$dst"; }; then
			rm -f "$dst.new"; failed=$n; break
		fi
		echo "  installed $dst"
	done
	sync
	[[ -n $failed ]] || return 0
	echo "  replacing $root$SBIN/jmsc200a-$failed failed; putting the previous versions back"
	for n in "${did[@]}"; do
		dst=$root$SBIN/jmsc200a-$n
		if [[ -f $bak/jmsc200a-$n ]]; then install -m 755 "$bak/jmsc200a-$n" "$dst"; else rm -f "$dst"; fi
	done
	sync
	return 1
}
echo "rescue system's tools (cache):"
replace_tools "$C" "$RBAK" $RESCUE_TOOLS || die "the rescue system's tools were not updated (previous versions restored)"
echo "main system's tools:"
replace_tools "$MAINROOT" "$MAINBAK/update-backup-$VER" $MAIN_TOOLS ||
	die "the main system's tools were not updated (previous versions restored); the rescue system's are, which is safe"
grep -q 'args-trial' "$C$SBIN/jmsc200a-trial-repair" && "$C$SBIN/jmsc200a-env" args-check quiet >/dev/null &&
	"$MAINROOT$SBIN/jmsc200a-env" args-check quiet >/dev/null || die "tool check after the update failed"
if [[ $kernel == trial ]]; then
	[[ $mounted == no ]] || { umount "$CACHE"; mounted=no; }
	"$SBIN/jmsc200a-kernel" install "$B/boot-ml.img" "$B/fire.dtb" ||
		die "kernel install failed (the tools are updated, which is safe); check sudo jmsc200a-kernel status before restarting"
	echo "Update to $VER done. Restart with: sudo reboot"
	echo "After two minutes: sudo jmsc200a-kernel status (trial kernel: none = confirmed)."
else
	echo "Update to $VER done; the kernel was already current, no restart needed."
fi
echo "Kernel parameters (optional, once): sudo jmsc200a-kernel args enable"
