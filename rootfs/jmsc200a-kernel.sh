#!/bin/sh
# Kernel updates: always one good kernel behind. Extra kernel parameters.
#   jmsc200a-kernel status
#   jmsc200a-kernel install NEW_BOOT_ML.IMG [NEW.DTB]
#   jmsc200a-kernel args [show | set "PARAMS" | add PARAM... | remove PARAM... | clear | enable]
# The new kernel is written to the inactive boot partition (mainline area at 24 MiB) and marked
# "on trial" together with a copy on cache; the previous good kernel stays in
# cache:/var/lib/jmsc200a/good-kernel/. If the new kernel does not finish
# booting, the rescue system restores the good kernel and restarts.
# A new device tree, if given, goes to 48 MiB (the current kernel's device tree) and is
# confirmed or restored together with the kernel. The fallback kernel at 0 keeps its own
# device tree at 52 MiB, which is never changed by an update.
# Extra kernel parameters (boot setting linux_args) are used by the main system only, never
# by the rescue system. A change is "on trial" like a kernel: the previous parameters stay in
# cache:/var/lib/jmsc200a/args-trial until the main system has started completely with the new
# ones; otherwise the rescue system restores them (jmsc200a-trial-repair).
set -u
CACHE=/mnt/jmsc200a-cache
BA=/dev/jmsc200a-boot
ENVTOOL=/usr/local/sbin/jmsc200a-env

usage() {
	echo "usage: jmsc200a-kernel status | install NEW_BOOT_ML.IMG [NEW.DTB]"
	echo "       jmsc200a-kernel args [show | set \"PARAMS\" | add PARAM... | remove PARAM... | clear | enable]"
	exit 2
}

if [ "$(stat -f -c %T / 2>/dev/null)" = btrfs ]; then MAIN=1; else MAIN=0; fi

cache_mount() {
	CACHE_HERE=0
	if [ $MAIN = 1 ]; then
		mkdir -p "$CACHE" || return 1
		if ! mountpoint -q "$CACHE"; then
			mount -t ext4 -o rw,noatime /dev/cache "$CACHE" 2>/dev/null || return 1
			CACHE_HERE=1
		fi
		CDIR="$CACHE/debian/var/lib/jmsc200a"
	else
		CDIR=/var/lib/jmsc200a
	fi
	[ -d "$CDIR" ]
}
cache_umount() {
	[ $MAIN = 1 ] && [ "$CACHE_HERE" = 1 ] && umount "$CACHE" 2>/dev/null
	return 0
}

write_boot() { # FILE
	f=$1
	sz=$(stat -c %s "$f")
	[ "$sz" -gt 4096 ] && [ "$sz" -le $((24 * 1024 * 1024)) ] || { echo "image size $sz invalid"; return 1; }
	head -c 8 "$f" | grep -q 'ANDROID!' || { echo "not an Android boot image (no ANDROID! header)"; return 1; }
	dd if="$f" of=$BA bs=1M seek=24 conv=notrunc 2>/dev/null || return 1
	sync
	md=$(dd if=$BA bs=1M skip=24 count=25 2>/dev/null | head -c "$sz" | md5sum | cut -d' ' -f1)
	[ "$md" = "$(md5sum < "$f" | cut -d' ' -f1)" ]
}

check_dtb() { # FILE
	_dsz=$(stat -c %s "$1")
	[ "$_dsz" -gt 64 ] && [ "$_dsz" -le $((256 * 1024)) ] || { echo "device tree size $_dsz invalid (max 256 KiB)"; return 1; }
	[ "$(od -An -tx1 -N4 "$1" | tr -d ' \n')" = d00dfeed ] || { echo "not a device tree (bad header)"; return 1; }
	grep -aq 'jio,jmsc200a' "$1" || { echo "this device tree is not for the JMSC200A"; return 1; }
}

write_dtb() { # FILE: the current kernel's device tree at 48 MiB, read back
	_dsz=$(stat -c %s "$1")
	dd if="$1" of=$BA bs=1M seek=48 conv=notrunc 2>/dev/null || return 1
	sync
	echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
	_dmd=$(dd if=$BA bs=1M skip=48 count=1 2>/dev/null | head -c "$_dsz" | md5sum | cut -d' ' -f1)
	[ "$_dmd" = "$(md5sum < "$1" | cut -d' ' -f1)" ]
}

paired_chain() { # the boot settings load the device tree that belongs to each kernel
	"$ENVTOOL" get /dev/env mainline_boot 2>/dev/null | grep -qF '${linux_dtb}'
}

# ---- extra kernel parameters (linux_args) ----
args_chain() { # the boot settings pass linux_args to the main system
	"$ENVTOOL" get /dev/env mainline_boot 2>/dev/null | grep -qF '${linux_args}'
}
args_cur() { "$ENVTOOL" get /dev/env linux_args 2>/dev/null || true; }
# main system, cache mounted: the rescue system on cache restores kernel parameters after a
# failed start (its trial repair knows the marker, its env tool checks the values)
rescue_ready() {
	_r=$CACHE/debian/usr/local/sbin
	grep -q 'args-trial' "$_r/jmsc200a-trial-repair" 2>/dev/null && "$_r/jmsc200a-env" args-check quiet >/dev/null 2>&1
}
rescue_not_ready() {
	echo "the rescue system on this box cannot restore kernel parameters after a failed start yet;"
	echo "update the box first (docs/UPDATES.md: update.sh updates the rescue system's tools)"
}
args_key() { printf '%s' "${1%%=*}" | tr 'A-Z-' 'a-z_'; } # the kernel treats - and _ alike
args_drop() { # ARGS KEY: ARGS without the parameters named KEY
	set -f; _o=
	for _w in $1; do [ "$(args_key "$_w")" = "$2" ] || _o="${_o:+$_o }$_w"; done
	set +f; printf '%s' "$_o"
}
args_in_cmdline() { # ARGS: every parameter is on this boot's command line
	set -f; _c=" $(cat /proc/cmdline 2>/dev/null) "
	for _w in $1; do case "$_c" in *" $_w "*) ;; *) set +f; return 1 ;; esac; done
	set +f
}
args_show() {
	cur=$(args_cur)
	echo "kernel parameters (linux_args): ${cur:-(none)}"
	if args_chain; then
		echo "boot settings: used by the main system, never by the rescue system"
	else
		echo "boot settings: this installation does not pass them yet (jmsc200a-kernel args enable)"
	fi
	if [ -n "$cur" ]; then
		if args_in_cmdline "$cur"; then echo "this boot: in use"; else echo "this boot: not in use (changed since this boot, or this is the rescue system)"; fi
	fi
	if cache_mount; then
		if [ "$MAIN" = 1 ]; then
			if rescue_ready; then echo "rescue system: restores the previous parameters after a failed start"; else echo "rescue system: cannot restore kernel parameters yet (update the box, docs/UPDATES.md)"; fi
		fi
		if [ -f "$CDIR/args-trial" ]; then
			echo "pending: not confirmed yet; if Linux does not start completely with them, the rescue system restores the previous ones: $(head -n 1 "$CDIR/args-trial" | sed 's/^$/(none)/')"
		fi
		cache_umount
	fi
}
args_change() { # NEW
	new=$1
	args_chain || {
		echo "this installation's boot settings do not pass kernel parameters yet;"
		echo "run 'jmsc200a-kernel args enable' once first"
		exit 1
	}
	"$ENVTOOL" args-check "$new" || { echo "not changed"; exit 1; }
	old=$(args_cur)
	if [ "$new" = "$old" ]; then echo "kernel parameters unchanged: ${new:-(none)}"; exit 0; fi
	cache_mount || { echo "cannot access the cache partition"; exit 1; }
	made=0
	if [ "$MAIN" = 1 ]; then
		if [ ! -f /run/jmsc200a-boot-ok ]; then
			echo "Boot not confirmed yet. Wait at least two minutes, then check systemctl status jmsc200a-boot-ok.service."
			cache_umount; exit 1
		fi
		if [ -f "$CDIR/kernel-trial" ]; then
			echo "A trial kernel is pending; restart and let it be confirmed before changing kernel parameters."
			cache_umount; exit 1
		fi
		rescue_ready || { rescue_not_ready; cache_umount; exit 1; }
		# keep the last confirmed parameters for the rescue system (only the first change since then)
		if [ ! -f "$CDIR/args-trial" ]; then
			if ! { printf '%s\n' "$old" > "$CDIR/args-trial.new" && sync && mv "$CDIR/args-trial.new" "$CDIR/args-trial" && sync; }; then
				echo "cannot write the trial marker on cache"; rm -f "$CDIR/args-trial.new"; cache_umount; exit 1
			fi
			made=1
		fi
	fi
	if ! out=$("$ENVTOOL" set /dev/env linux_args "$new" 2>&1); then
		echo "$out"
		[ $made = 0 ] || { rm -f "$CDIR/args-trial"; sync; }
		echo "not changed"
		cache_umount; exit 1
	fi
	echo "kernel parameters (linux_args): ${new:-(none)} (boot settings written and verified)"
	if [ "$MAIN" = 1 ]; then
		prev=$(head -n 1 "$CDIR/args-trial")
		cache_umount
		echo "the next start of the main system adds them at the end of its kernel command line;"
		echo "the rescue system never uses them."
		echo "if Linux does not start completely with them, the box tries once more, then starts"
		echo "the rescue system, which restores the previous parameters (${prev:-none}) and restarts"
		echo "Linux. If the box stops without restarting, switch it off and on: every start counts."
		echo "restart now to test them: sudo reboot"
	else
		# the rescue system: an explicit change replaces any pending one, no trial
		rm -f "$CDIR/args-trial"; sync
		cache_umount
		echo "used from the next start of the main system (start it with: jmsc200a-boot linux; reboot)"
	fi
}
args_enable() {
	if args_chain; then echo "kernel parameters: already supported by this installation's boot settings"; exit 0; fi
	if [ "$MAIN" = 1 ]; then
		cache_mount || { echo "cannot access the cache partition"; exit 1; }
		rescue_ready || { rescue_not_ready; cache_umount; exit 1; }
		cache_umount
	fi
	"$ENVTOOL" check /dev/env | grep -q '^verdict: SAFE$' || {
		"$ENVTOOL" check /dev/env
		echo "the boot settings are not in a safe state; nothing changed"
		exit 1
	}
	echo "updating the boot settings (mainline_boot) so that they pass kernel parameters to the main system"
	"$ENVTOOL" upgrade-chain /dev/env || { echo "nothing changed"; exit 1; }
	args_chain || { echo "check after the update failed; see jmsc200a-env check /dev/env"; exit 1; }
	echo "done; set parameters with: jmsc200a-kernel args add PARAM"
}
args_main() {
	[ "$(id -u)" = 0 ] || { echo "run it as root (sudo jmsc200a-kernel args ...)"; exit 1; }
	sub=${1:-show}
	[ $# = 0 ] || shift
	case "$sub" in
	show) [ $# = 0 ] || usage; args_show ;;
	enable) [ $# = 0 ] || usage; args_enable ;;
	clear) [ $# = 0 ] || usage; args_change "" ;;
	set) [ $# = 1 ] || usage; args_change "$1" ;;
	add | remove)
		[ $# -ge 1 ] || usage
		new=$(args_cur)
		for p in "$@"; do
			case "$p" in *' '* | '') echo "one parameter per argument: '$p'"; exit 1 ;; esac
			k=$(args_key "$p")
			if [ "$sub" = remove ]; then
				n2=$(args_drop "$new" "$k")
				[ "$n2" != "$new" ] || { echo "not set: $p"; exit 1; }
				new=$n2
			else # add replaces a parameter of the same name
				"$ENVTOOL" args-check "$p" || { echo "not changed"; exit 1; }
				new=$(args_drop "$new" "$k"); new="${new:+$new }$p"
			fi
		done
		args_change "$new"
		;;
	*) usage ;;
	esac
}

case "${1:-}" in
status)
	[ $# = 1 ] || usage
	cache_mount || { echo "cannot access the cache partition"; exit 1; }
	GOOD=$CDIR/good-kernel/boot-ml.img
	echo "running kernel: $(uname -r)"
	if [ -f "$GOOD" ]; then
		echo "good kernel on cache: $(stat -c %s "$GOOD") bytes, md5 $(md5sum < "$GOOD" | cut -d' ' -f1)"
	else
		echo "good kernel on cache: MISSING"
	fi
	if [ -f "$CDIR/good-kernel/fire.dtb" ]; then
		echo "good device tree on cache: $(stat -c %s "$CDIR/good-kernel/fire.dtb") bytes, md5 $(md5sum < "$CDIR/good-kernel/fire.dtb" | cut -d' ' -f1)"
	else
		echo "good device tree on cache: MISSING"
	fi
	if paired_chain; then
		echo "device tree updates: supported"
	else
		echo "device tree updates: not supported by this installation's boot settings"
	fi
	if args_chain; then
		_a=$(args_cur)
		echo "kernel parameters (linux_args): ${_a:-(none)}"
	else
		echo "kernel parameters (linux_args): not supported by this installation's boot settings (jmsc200a-kernel args enable)"
	fi
	[ ! -f "$CDIR/args-trial" ] || echo "kernel parameters: pending (not confirmed yet)"
	if [ -f "$CDIR/kernel-trial" ]; then
		echo "trial kernel: pending ($(cat "$CDIR/kernel-trial"))"
	else
		echo "trial kernel: none"
	fi
	cache_umount
	;;
install)
	[ $# = 2 ] || [ $# = 3 ] || usage
	NEWDT=${3:-}
	if [ -n "$NEWDT" ]; then
		[ -f "$NEWDT" ] || { echo "no such file: $NEWDT"; exit 1; }
		check_dtb "$NEWDT" || exit 1
		paired_chain || {
			echo "this installation loads one device tree for every kernel, so a new device tree"
			echo "cannot be tried safely; install the release with the installer instead"
			exit 1
		}
	fi
	[ -b "$BA" ] && [ "$(readlink "$BA")" = "/dev/$(/usr/local/sbin/jmsc200a-env inactive /dev/env)" ] ||
		{ echo "boot slot mismatch"; exit 1; }
	if [ "$MAIN" = 1 ] && [ ! -f /run/jmsc200a-boot-ok ]; then
		echo "Boot not confirmed yet. Wait at least two minutes, then check systemctl status jmsc200a-boot-ok.service."
		exit 1
	fi
	NEW=$2
	[ -f "$NEW" ] || { echo "no such file: $NEW"; exit 1; }
	sz=$(stat -c %s "$NEW")
	[ "$sz" -gt 4096 ] && [ "$sz" -le $((24 * 1024 * 1024)) ] || { echo "image size $sz invalid (max 24 MiB)"; exit 1; }
	head -c 8 "$NEW" | grep -q 'ANDROID!' || { echo "not an Android boot image (no ANDROID! header)"; exit 1; }
	cache_mount || { echo "cannot access the cache partition"; exit 1; }
	if [ -f "$CDIR/kernel-trial" ]; then
		echo "A trial is already pending; reboot before installing another kernel."
		cache_umount; exit 1
	fi
	if [ -f "$CDIR/args-trial" ]; then
		echo "New kernel parameters are pending; reboot and let them be confirmed before installing a kernel."
		cache_umount; exit 1
	fi
	GOOD=$CDIR/good-kernel/boot-ml.img
	if [ ! -f "$GOOD" ]; then
		echo "no good kernel recorded on cache ($GOOD missing); refusing"
		cache_umount; exit 1
	fi
	GOODDT=$CDIR/good-kernel/fire.dtb
	if [ -n "$NEWDT" ] && ! { [ -f "$GOODDT" ] && check_dtb "$GOODDT" >/dev/null; }; then
		echo "no valid good device tree recorded on cache ($GOODDT); refusing"
		cache_umount; exit 1
	fi
	mkdir -p "$CDIR/good-kernel"
	# stash the trial image(s) and marker before the inactive boot partition is touched, so a crash
	# at any point leaves either the old kernel confirmed or a repair pending
	rm -f "$CDIR/trial.dtb"
	if ! { cp "$NEW" "$CDIR/trial.img.new" && sync && mv "$CDIR/trial.img.new" "$CDIR/trial.img"; }; then
		echo "cannot save trial.img on cache"; cache_umount; exit 1
	fi
	md=$(md5sum < "$CDIR/trial.img" | cut -d' ' -f1)
	mark="$md $sz"
	if [ -n "$NEWDT" ]; then
		if ! { cp "$NEWDT" "$CDIR/trial.dtb.new" && sync && mv "$CDIR/trial.dtb.new" "$CDIR/trial.dtb"; }; then
			echo "cannot save trial.dtb on cache"; rm -f "$CDIR/trial.img" "$CDIR/trial.dtb.new"; cache_umount; exit 1
		fi
		dmd=$(md5sum < "$CDIR/trial.dtb" | cut -d' ' -f1)
		dsz=$(stat -c %s "$CDIR/trial.dtb")
		mark="$mark $dmd $dsz"
	fi
	if ! { printf '%s\n' "$mark" > "$CDIR/kernel-trial.new" && mv "$CDIR/kernel-trial.new" "$CDIR/kernel-trial" && sync; }; then
		echo "cannot write the trial marker on cache"; rm -f "$CDIR/trial.img" "$CDIR/trial.dtb" "$CDIR/kernel-trial" "$CDIR/kernel-trial.new"; cache_umount; exit 1
	fi
	ok=1
	write_boot "$CDIR/trial.img" || ok=0
	if [ $ok = 1 ] && [ -n "$NEWDT" ]; then write_dtb "$CDIR/trial.dtb" || ok=0; fi
	if [ $ok = 0 ]; then
		echo "writing the inactive boot partition failed; restoring the good kernel"
		rok=1
		write_boot "$GOOD" || rok=0
		if [ -n "$NEWDT" ]; then write_dtb "$GOODDT" || rok=0; fi
		if [ $rok = 1 ]; then
			rm -f "$CDIR/kernel-trial" "$CDIR/trial.img" "$CDIR/trial.dtb"
		else
			echo "WARNING: could not restore the good kernel; leaving repair pending"
		fi
		cache_umount; exit 1
	fi
	cache_umount
	echo "trial kernel written to the inactive boot partition ($sz bytes, md5 $md)"
	[ -z "$NEWDT" ] || echo "trial device tree written with it ($dsz bytes, md5 $dmd)"
	echo "the good kernel stays on cache; if the new kernel does not start completely,"
	echo "the rescue system restores it automatically."
	echo "restart now to test it: reboot"
	;;
args)
	shift
	args_main "$@"
	;;
*) usage ;;
esac
