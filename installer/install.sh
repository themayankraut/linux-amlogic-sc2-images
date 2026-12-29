#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# JMSC200A Linux installer for Linux (and macOS) PCs.
#   ./install.sh [install|check|restore|diagnose] [-s SERIAL] [--root-jar PATH] [--dry-run]
# Needs: adb, sha256sum (or shasum), ssh/scp for restoring from Linux.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
cd "$HERE" || exit 1
VERSION=$(head -n 1 VERSION 2>/dev/null || echo dev)
D=/data/local/tmp/jmsc200a
LOG="$HERE/install-log-$(date +%Y%m%d-%H%M%S).txt"
SERIAL=""; ROOTJAR=""; ACTION=""; ROOTMODE=""; BACKUPDIR=""; DRYRUN=0
while [ $# -gt 0 ]; do
	case "$1" in
	-s) SERIAL=$2; shift ;;
	--root-jar) ROOTJAR=$2; shift ;;
	--dry-run) DRYRUN=1 ;;
	install|check|restore|diagnose) ACTION=$1 ;;
	*) echo "usage: $0 [install|check|restore|diagnose] [-s SERIAL] [--root-jar PATH] [--dry-run]"; exit 2 ;;
	esac
	shift
done

say() { echo "$*" | tee -a "$LOG"; }
head_() { say ""; say "=== $*"; }
ok() { say "  OK  $*"; }
warn() { say "  !   $*"; }
die() { say ""; say "STOPPED: $*"; say "The log is in $LOG"; exit 1; }
ask() { printf '%s ' "$1" >&2; read -r REPLY; echo "$1 -> $REPLY" >> "$LOG"; }
yesno() { while :; do ask "$1 [y/n]"; case "$REPLY" in y|Y|yes) return 0 ;; n|N|no) return 1 ;; esac; done; }
sha() { if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }
# </dev/null: adb shell must never read the installer's input (it would eat the answers)
adb_() { if [ -n "$SERIAL" ]; then adb -s "$SERIAL" "$@" </dev/null; else adb "$@" </dev/null; fi; }

warning() {
	cat <<'EOF' | tee -a "$LOG"

  +-----------------------------------------------------------------------+
  |  FLASH AT YOUR OWN RISK                                               |
  |  This changes the software on the box's internal storage. A mistake,  |
  |  a power cut or an unknown bug can leave the box unable to start,     |
  |  possibly for good. The author is NOT responsible for any damage,     |
  |  bricked device or lost data. There is NO warranty (LICENSE, 11-12).  |
  |  Use only a box you own and can afford to lose (not a rented one).    |
  |  Tested on the author's own JMSC200A units only.                      |
  |  Installing ERASES Android's user data (apps, logins, files).         |
  +-----------------------------------------------------------------------+
EOF
}

test_release() {
	head_ "Checking the downloaded files"
	[ -f SHA256SUMS ] || die "SHA256SUMS missing: unpack the whole zip"
	if sha -c SHA256SUMS > /tmp/jmsc200a-sums.$$ 2>&1; then
		ok "all $(wc -l < SHA256SUMS | tr -d ' ') files are intact (version $VERSION)"
	else
		grep -v ': OK$' /tmp/jmsc200a-sums.$$ | tee -a "$LOG"
		die "the release files are damaged: download the zip again"
	fi
	rm -f /tmp/jmsc200a-sums.$$
}

need_adb() {
	command -v adb >/dev/null || die "adb is missing (Debian/Ubuntu: sudo apt install adb; or Google's platform-tools)"
}

select_box() {
	head_ "Connecting to the box"
	say "  On the box: Developer options > USB debugging ON, then connect the USB cable"
	say "  (or type the box's IP address to use network debugging)."
	while :; do
		devs=$(adb devices | sed 1d | awk 'NF>=2 {print $1" "$2}')
		[ -n "$SERIAL" ] && devs=$(echo "$devs" | awk -v s="$SERIAL" '$1==s')
		echo "$devs" | grep -q ' unauthorized' && warn "allow USB debugging on the TV ('Always allow')"
		ready=$(echo "$devs" | awk '$2=="device" {print $1}')
		n=$(echo "$ready" | grep -c .)
		if [ "$n" = 1 ]; then SERIAL=$ready; break; fi
		if [ "$n" -gt 1 ]; then
			echo "$ready" | nl -w4 -s') ' | tee -a "$LOG"
			ask "  Which one is the JMSC200A (number)?"
			SERIAL=$(echo "$ready" | sed -n "${REPLY}p"); [ -n "$SERIAL" ] && break
			continue
		fi
		ask "  No box found. Enter = look again, an IP address, or q:"
		case "$REPLY" in
		q) exit 1 ;;
		*.*.*.*) case "$REPLY" in *:*) adb connect "$REPLY" ;; *) adb connect "$REPLY:5555" ;; esac >/dev/null ;;
		esac
	done
	m=$(adb_ shell getprop ro.product.model | tr -d '\r')
	ok "connected: $SERIAL ($m)"
	[ "$m" = JMSC200A ] || die "this device is '$m', not a JMSC200A"
}

find_root() {
	head_ "Root access"
	if [ "$(adb_ shell id -u | tr -d '\r')" = 0 ]; then ROOTMODE=direct; ok "adb runs as root"; return; fi
	JARPATH=""
	if [ -n "$ROOTJAR" ]; then
		JARPATH=$ROOTJAR
	elif [ -f "$HERE/rootshell2.jar" ]; then
		JARPATH=$HERE/rootshell2.jar
	fi
	if [ -n "$JARPATH" ]; then
		adb_ push "$JARPATH" /data/local/tmp/jmsc200a-root.jar >/dev/null
		if [ "$(adb_ shell "CLASSPATH=/data/local/tmp/jmsc200a-root.jar /system/bin/app_process / RootShell2 -c 'id -u'" | tr -d '\r')" = 0 ]; then
			ROOTMODE=jar; ok "root through rootshell2.jar"; return
		fi
		warn "rootshell2.jar found but did not provide root"
	else
		if [ "$(adb_ shell '[ -f /data/local/tmp/rootshell2.jar ] && echo found' | tr -d '\r')" = found ]; then
			adb_ shell 'cp /data/local/tmp/rootshell2.jar /data/local/tmp/jmsc200a-root.jar' >/dev/null
			if [ "$(adb_ shell "CLASSPATH=/data/local/tmp/jmsc200a-root.jar /system/bin/app_process / RootShell2 -c 'id -u'" | tr -d '\r')" = 0 ]; then
				ROOTMODE=jar; ok "root through rootshell2.jar (on device)"; return
			fi
			warn "rootshell2.jar found on device but did not provide root"
		fi
	fi
	if [ "$(adb_ shell "su -c 'id -u' 2>/dev/null" | tr -d '\r')" = 0 ]; then ROOTMODE=su; ok "root through su (Magisk)"; return; fi
	say ""
	say "  No root access. The installer needs administrative (root) access on the box."
	say "  Two methods are supported (set up one of them before running the installer):"
	say ""
	say "  Option A: rootshell2.jar"
	say "    Place rootshell2.jar in the installer folder (next to install.sh),"
	say "    or push it to the box: adb push rootshell2.jar /data/local/tmp/"
	say ""
	say "  Option B: Magisk"
	say "    Install Magisk on the box and allow root access when prompted on the TV."
	say "    The installer uses 'su' for root."
	die "no root access (see the two options above)"
}

# root SCRIPT [quiet] -> output in $HERE/.last-run, streamed unless quiet
root() {
	t=$(mktemp); printf '%s\n' "$1" > "$t"
	adb_ shell "mkdir -p $D" >/dev/null; adb_ push "$t" "$D/_run.sh" >/dev/null; rm -f "$t"
	case $ROOTMODE in
	direct) c="sh $D/_run.sh" ;;
	su) c="su -c 'sh $D/_run.sh'" ;;
	jar) c="CLASSPATH=/data/local/tmp/jmsc200a-root.jar /system/bin/app_process / RootShell2 -c 'sh $D/_run.sh'" ;;
	esac
	if [ "${2:-}" = quiet ]; then
		adb_ shell "$c" 2>&1 | tr -d '\r' > "$HERE/.last-run"
	else
		adb_ shell "$c" 2>&1 | tr -d '\r' | tee "$HERE/.last-run" | sed 's/^/  | /' | tee -a "$LOG"
	fi
}

step_check() {
	head_ "Checking the box (read-only)"
	adb_ shell "mkdir -p $D" >/dev/null
	adb_ push box/jmsc200a-env "$D/jmsc200a-env" >/dev/null
	adb_ push box/check.sh "$D/check.sh" >/dev/null
	adb_ push box/slot.sh "$D/slot.sh" >/dev/null || die "copying slot helper failed"
	root "chmod 755 $D/jmsc200a-env; sh $D/check.sh $D"
	grep -q '^RESULT: PASS' .last-run || die "the box did not pass the check (see the FAIL lines)"
	ok "the box passed the check"
}

test_backup() { # DIR
	[ -f "$1/SHA256SUMS" ] || return 1
	for f in env.img boot_a.img boot_b.img misc.img cache.img; do
		[ -f "$1/$f" ] && grep -qF "  $f" "$1/SHA256SUMS" || return 1
	done
	[ "$(wc -l < "$1/SHA256SUMS")" -ge 20 ] || return 1
	( cd "$1" && sha -c SHA256SUMS >/dev/null 2>&1 )
}

step_backup() {
	head_ "Backup of the box to this PC"
	sn=$(adb_ shell getprop ro.serialno | tr -d '\r' | tr -c 'A-Za-z0-9_\n-' _)
	mkdir -p backups
	for p in $(ls -d backups/backup-"$sn"-* 2>/dev/null | sort -r); do
		say "  Checking the earlier backup $p ..."
		if test_backup "$p" && yesno "  It is complete and intact. Use it (no new backup)?"; then BACKUPDIR=$HERE/$p; return; fi
	done
	free=$(df -Pk . | awk 'NR==2 {print $4}')
	[ "$free" -ge 6291456 ] || die "not enough free space here (need 6 GB)"
	dir=backups/backup-$sn-$(date +%Y%m%d-%H%M)
	say "  Copying every partition except Android's user data (about 4 GB, 5-15 minutes)."
	adb_ push box/backup.sh "$D/backup.sh" >/dev/null
	root "sh $D/backup.sh $D"
	grep -q '^BACKUP OK' .last-run || die "backup on the box failed"
	mkdir -p "$dir"
	adb_ pull "$D/backup/." "$dir" | tail -1
	say "  Checking every file of the backup on the PC..."
	test_backup "$dir" || die "the backup on the PC is not complete; run the installer again"
	ok "backup complete and verified: $dir"
	root "rm -rf $D/backup" quiet
	say "  KEEP THIS FOLDER (and a copy elsewhere): it is your way back to stock Android."
	BACKUPDIR=$HERE/$dir
}

RESERVED=" root daemon bin sys sync games man lp mail news uucp proxy www-data backup list irc _apt nobody systemd-network systemd-timesync systemd-resolve messagebus avahi sshd polkitd tss admin user test jmsc200a "
step_account() {
	head_ "Your Linux account"
	while :; do
		ask "  User name (lowercase letters, digits, - or _; starts with a letter):"
		USERNAME=$REPLY
		echo "$USERNAME" | grep -Eq '^[a-z][a-z0-9_-]{0,31}$' || { warn "not a valid user name"; continue; }
		case "$RESERVED" in *" $USERNAME "*) warn "reserved, choose another"; continue ;; esac
		break
	done
	while :; do
		printf '  Password (at least 8 characters): '; stty -echo; read -r P1; stty echo; echo
		printf '  Password again: '; stty -echo; read -r P2; stty echo; echo
		[ "$P1" = "$P2" ] || { warn "the passwords differ"; continue; }
		[ ${#P1} -ge 8 ] || { warn "too short"; continue; }
		break
	done
	PUBKEY=""
	if command -v ssh-keygen >/dev/null && yesno "  Also log in from this PC with an SSH key?"; then
		k=$HOME/.ssh/id_ed25519
		[ -f "$k.pub" ] || { mkdir -p "$HOME/.ssh"; ssh-keygen -q -t ed25519 -N '' -f "$k"; }
		PUBKEY=$(head -n 1 "$k.pub")
	fi
	ok "account: $USERNAME"
}

confirm_risk() {
	warning
	say "  Next: the inactive boot partition, cache and the boot settings are written,"
	say "  then the box restarts and erases Android's user data to install Linux."
	say "  Keep the box powered during the whole installation (up to 45 minutes), even"
	say "  when the TV shows only the boot logo for a long time."
	ask "  Type I ACCEPT THE RISK to install, anything else to stop:"
	[ "$REPLY" = "I ACCEPT THE RISK" ] || { say "  Stopped. Nothing was written to the box."; exit 0; }
}

step_stage1() {
	head_ "Copying Linux to the box"
	root "df -k /data | awk 'NR==2 {print \$4}'" quiet
	free=$(tail -n 1 .last-run)
	[ "${free:-0}" -ge 2200000 ] 2>/dev/null || die "not enough free space in Android's /data (2.2 GB)"
	for f in box/jmsc200a-env box/jmsc200a-fw box/stage1.sh box/slot.sh box/STAGE1.SHA256SUMS images/boot-ml.img images/fire.dtb images/rescue.img; do
		say "  ${f#*/}"; adb_ push "$f" "$D/${f#*/}" >/dev/null || die "copying $f failed"
	done
	t=$(mktemp -d)
	printf 'USER=%s\n' "$USERNAME" > "$t/install-user"
	printf '%s' "$P1" > "$t/install-password"; P1=""; P2=""
	[ -n "$PUBKEY" ] && printf '%s\n' "$PUBKEY" > "$t/user-authorized_keys" || : > "$t/user-authorized_keys"
	adb_ push "$BACKUPDIR/env.img" "$D/backup-env.img" >/dev/null || die "backup env transfer failed"
	cp "$BACKUPDIR/SHA256SUMS" "$t/backup-verified" || die "missing backup checksums"
	for f in install-user install-password user-authorized_keys backup-verified; do
		adb_ push "$t/$f" "$D/$f" >/dev/null || { rm -rf "$t"; die "copying $f failed"; }
	done
	rm -rf "$t"
	head_ "Installing, stage 1 (from Android)"
	# detached on the box with its own log, followed over plain adb (see install.ps1)
	root "cd $D && chmod 755 jmsc200a-env jmsc200a-fw && rm -f stage1.log && : > stage1.log && chmod 644 stage1.log && (setsid sh $D/stage1.sh > $D/stage1.log 2>&1 < /dev/null &)" quiet
	seen=0; result=""; gone=0; start=$(date +%s)
	while [ $(( $(date +%s) - start )) -lt 1200 ]; do
		if ! adb_ shell "cat $D/stage1.log 2>/dev/null" | tr -d '\r' > .stage1.log; then
			gone=$((gone + 1)); [ $gone -ge 3 ] && break; sleep 2; continue
		fi
		gone=0
		n=$(wc -l < .stage1.log)
		[ "$n" -gt "$seen" ] && sed -n "$((seen + 1)),${n}p" .stage1.log | sed 's/^/  | /' | tee -a "$LOG"
		seen=$n
		result=$(sed -n 's/^STAGE1 RESULT: //p' .stage1.log)
		[ -n "$result" ] && break
		sleep 1
	done
	if [ "$result" = FAILED ]; then
		root "rm -f $D/install-password" quiet
		die "stage 1 stopped (see the ABORT line). The box was not restarted; its boot settings are unchanged."
	fi
	if [ "$result" = OK ]; then ok "stage 1 complete; the box is restarting"; return; fi
	warn "the box stopped answering before stage 1 reported its result (it probably restarted)."
}

port22() { # host -> 0 if TCP 22 answers
	if command -v nc >/dev/null; then nc -z -w 2 "$1" 22 2>/dev/null
	else timeout 3 sh -c "exec 3<>/dev/tcp/$1/22" 2>/dev/null; fi
}

wait_linux() {
	head_ "Waiting for Linux"
	say "  The box now installs Linux by itself. DO NOT UNPLUG THE BOX, even if the TV"
	say "  shows only the boot logo for a long time. What happens:"
	say "   1. rescue system (under a minute): prepares the Linux file system, restarts"
	say "   2. first start: Debian is unpacked. The TV shows ONLY the boot logo, with no"
	say "      text and no progress, for about 5 minutes (server image) or about 15"
	say "      minutes (Desktop image). This is normal."
	say "   3. Linux starts: a text login (server image) or the desktop (Desktop image)"
	say "  In total up to about 25 minutes. Unplugging the box now stops the installation"
	say "  (Android comes back, or the box stays in the rescue system; docs/RECOVERY.md, case C)."
	say "  The box must be on Ethernet to be found."
	start=$(date +%s); state=""; next=60; gone=0; rsince=0; rwarned=""
	while [ $(( $(date +%s) - start )) -lt 2700 ]; do
		el=$(( $(date +%s) - start ))
		t=$(printf '%02d:%02d' $((el / 60)) $((el % 60)))
		if [ $el -ge $next ]; then
			next=$((next + 60))
			case $state in
			rescue) what="rescue system running (step 1 of 3)" ;;
			unpack) what="probably unpacking Debian (step 2 of 3, the TV shows only the logo)" ;;
			*) what="installing (the box is not visible on the network yet; this is normal)" ;;
			esac
			say "  [$t] still waiting: $what. Do not unplug the box."
			[ $((el / 60)) = 30 ] && warn "this is taking longer than usual. Leave the box on for 15 more minutes."
			if [ "$state" = rescue ] && [ $((el - rsince)) -ge 900 ] && [ -z "$rwarned" ]; then
				rwarned=1
				warn "the rescue system has been running for over 15 minutes: the installation has"
				warn "probably stopped. Leave the box on and see docs/RECOVERY.md, case C."
			fi
		fi
		if port22 jmsc200a.local; then LINUXHOST=jmsc200a.local; say "  [$t] Linux is up"; return 0; fi
		if port22 jmsc200a-rescue.local; then
			gone=0
			[ "$state" != rescue ] && { state=rescue; rsince=$el; say "  [$t] rescue system is running (step 1 of 3)"; }
		elif [ "$state" = rescue ]; then
			gone=$((gone + 1))
			if [ $gone -ge 3 ]; then
				state=unpack
				say "  [$t] the rescue system has finished; the box restarted and unpacks Debian now."
				say "          The TV shows ONLY the boot logo for about 5 (server) to 15 (Desktop) minutes."
				say "          Do not unplug the box."
			fi
		fi
		if [ $el -gt 120 ] && adb devices | grep -q "^${SERIAL}[[:space:]]*device"; then
			warn "Android has started instead of Linux: the installation did not finish"
			warn "(usually the box lost power during the installation)."
			warn "Keep your existing backup folder and do NOT make a new backup. To try again:"
			warn "3) Return to stock Android with that backup, then 1) Install (docs/RECOVERY.md, case C)."
			step_diagnose; die "see the diagnostics file and docs/RECOVERY.md"
		fi
		sleep 5
	done
	return 1
}

step_install() {
	test_release; need_adb; select_box; find_root; step_check; step_backup; step_account; confirm_risk; step_stage1
	LINUXHOST=""
	if wait_linux; then
		head_ "Result"
		say "  INSTALLATION COMPLETE"
		say "  Log in with:  ssh $USERNAME@$LINUXHOST   (Wi-Fi: sudo nmtui)"
	else
		warn "Linux did not answer on the network within 45 minutes."
		say "  If the TV shows a login screen, it worked: log in there and run 'ip addr'."
		say "  If the TV still shows only the boot logo, leave the box on for 15 more minutes"
		say "  and look again. Otherwise see docs/RECOVERY.md, case C."
	fi
	say "  Your backup: $BACKUPDIR"
}

step_diagnose() {
	head_ "Diagnostics from the box (read-only)"
	f=$HERE/diagnostics-$(date +%Y%m%d-%H%M%S).txt
	root "E=$D/jmsc200a-env
echo '== eMMC'; s=\$(blockdev --getsize64 /dev/block/mmcblk0 2>/dev/null); echo \"size: \${s:-unknown}\${s:+ bytes}\"
for f in name manfid oemid prv fwrev firmware_version rev date; do v=\$(cat /sys/block/mmcblk0/device/\$f 2>/dev/null); echo \"\$f: \${v:-unknown}\"; done
case \$(getprop ro.boot.slot_suffix) in _a) B=/dev/block/by-name/boot_b ;; _b) B=/dev/block/by-name/boot_a ;; *) exit 1 ;; esac
echo '== boot settings'; [ -x \$E ] && \$E check /dev/block/by-name/env | grep -v '^bootcmd'
[ -x \$E ] && for v in linux_tries linux_off linux_next; do echo \"\$v=\$(\$E get /dev/block/by-name/env \$v 2>/dev/null)\"; done
echo '== breadcrumbs'; dd if=\$B bs=512 skip=122880 count=8 2>/dev/null | tr -d '\\000' | strings | head -20
echo '== last Linux log'; dd if=\$B bs=1M skip=56 count=1 2>/dev/null | tr -d '\\000' | head -c 200000" quiet
	cp .last-run "$f"; ok "saved: $f"
	grep -E 'STAGE2|ABORT|FAIL|INITRD-ML|linux_tries' "$f" | head -15
}

pick_backup() {
	ls -d backups/backup-* 2>/dev/null | sort -r | nl -w4 -s') '
	ask "  Number of the backup, or the path of a backup folder:"
	case "$REPLY" in
	*[!0-9]*) BACKUPDIR=$REPLY ;;
	*) BACKUPDIR=$HERE/$(ls -d backups/backup-* 2>/dev/null | sort -r | sed -n "${REPLY}p") ;;
	esac
}

step_restore() {
	head_ "Return to stock Android"
	say "  Restores the original boot settings and inactive boot partition and makes"
	say "  Android do a factory reset on the next start: Linux and its files are erased."
	pick_backup
	test_backup "$BACKUPDIR" || die "the backup is incomplete or damaged"
	ok "backup verified: $BACKUPDIR"
	t=$(mktemp -d)
	cp "$BACKUPDIR/env.img" "$BACKUPDIR/boot_a.img" "$BACKUPDIR/boot_b.img" "$BACKUPDIR/misc.img" box/jmsc200a-env "$t/" || die "cannot stage backup"
	grep -E ' (env|boot_[ab]|misc)\.img$' "$BACKUPDIR/SHA256SUMS" > "$t/SHA256SUMS"
	cp box/restore-stock.sh "$t/"
	say "  Where is the box now?  1) in Linux   2) in Android (adb works)"
	ask "  1 or 2:"; w=$REPLY
	warning
	ask "  Type I ACCEPT THE RISK to restore, anything else to stop:"
	[ "$REPLY" = "I ACCEPT THE RISK" ] || { rm -rf "$t"; say "  Stopped."; exit 0; }
	if [ "$w" = 1 ]; then
		ask "  Box address [jmsc200a.local]:"; h=${REPLY:-jmsc200a.local}
		ask "  Your Linux user name:"; u=$REPLY
		ssh "$u@$h" "rm -rf /tmp/jmsc200a-restore && mkdir -p /tmp/jmsc200a-restore" || die "ssh failed"
		scp -q "$t/env.img" "$t/boot_a.img" "$t/boot_b.img" "$t/misc.img" "$t/SHA256SUMS" "$u@$h:/tmp/jmsc200a-restore/" || die "copy failed"
		ssh -t "$u@$h" "sudo /usr/local/sbin/jmsc200a-restore-stock /tmp/jmsc200a-restore --factory-reset" || die "restore failed; nothing was rebooted"
		ssh -t "$u@$h" "sudo systemctl reboot" 2>/dev/null
	else
		need_adb; select_box; find_root
		adb_ shell "mkdir -p $D/restore" >/dev/null
		for f in env.img boot_a.img boot_b.img misc.img SHA256SUMS restore-stock.sh jmsc200a-env; do
			adb_ push "$t/$f" "$D/restore/$f" >/dev/null || die "copying $f failed"
		done
		root "chmod 755 $D/restore/jmsc200a-env && sh $D/restore/restore-stock.sh $D/restore --factory-reset && echo RESTORE-OK && sync && sleep 2 && reboot"
		grep -q '^RESTORE-OK' .last-run || die "restore failed; nothing was rebooted"
	fi
	rm -rf "$t"
	ok "restored: the box restarts, Android recovery wipes the Linux data, then Android starts."
}

say "JMSC200A Linux installer, version $VERSION (log: $LOG)"
if [ $DRYRUN = 1 ]; then
	need_adb; select_box; find_root
	say ""; say "Dry run complete. Detected root mode: $ROOTMODE"
	exit 0
fi
if [ -z "$ACTION" ]; then
	warning
	say "  1) Install Linux   2) Only check the box   3) Return to stock Android   4) Diagnostics   q) Quit"
	ask "Choose:"
	case "$REPLY" in 1) ACTION=install ;; 2) ACTION=check ;; 3) ACTION=restore ;; 4) ACTION=diagnose ;; *) exit 0 ;; esac
fi
case "$ACTION" in
install) step_install ;;
check) test_release; need_adb; select_box; find_root; step_check ;;
restore) step_restore ;;
diagnose) need_adb; select_box; find_root; adb_ push box/jmsc200a-env "$D/jmsc200a-env" >/dev/null
	root "chmod 755 $D/jmsc200a-env" quiet; step_diagnose ;;
esac
