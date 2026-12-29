#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# For a box whose installation stopped in the rescue system: the power was cut
# during the first start, while the TV showed only the boot logo, so Debian was
# never completely unpacked and every power-on now starts the rescue system.
# Run by hand, as root, IN THE RESCUE SYSTEM (TV login or
# ssh root@jmsc200a-rescue.local; password = the one chosen in the installer):
#   sh rescue-retry-first-start.sh          status only (default), changes nothing
#   sh rescue-retry-first-start.sh retry    repeat the first start
# "retry" repeats the end of the installation's stage 2: an empty Linux file
# system on userdata (Android's user data is already erased at this point),
# boot counter 0, restart. The next start unpacks Debian again from the copy
# that is still on the cache partition and creates the account chosen in the
# installer. It refuses unless all of this holds: running in the rescue
# system, stage 2 completed, Linux has never run on this box (no snapshots),
# userdata is a btrfs WITHOUT a complete Linux, and the Debian copy on cache
# is intact. Nothing else (boot settings, boot partitions, Android) changes.
set -u
E=/usr/local/sbin/jmsc200a-env
D=/var/lib/jmsc200a
P=$D/payload
LOG=/var/log/jmsc200a-install.log
UD=/dev/userdata
C=/run/jmsc200a-retry
why=""

no() { why="$why
  - $*"; }

echo "== JMSC200A: retry the first start ($(date -u '+%F %T') UTC, box clock)"
case " $(cat /proc/cmdline) " in
*" jroot=cache "*) ;;
*) echo "REFUSED: this is not the rescue system (run this tool there)"; exit 1 ;;
esac
[ "$(id -u)" = 0 ] || { echo "REFUSED: run it as root"; exit 1; }
[ -x "$E" ] || { echo "REFUSED: $E missing"; exit 1; }
echo "boot counter: linux_tries=$("$E" get /dev/env linux_tries 2>/dev/null)"

echo "== installation log (last 20 lines of $LOG)"
tail -n 20 "$LOG" 2>/dev/null | sed 's/^/  /' || echo "  (none)"
# the last stage-2 run must have completed (lines after its header)
if [ "$(awk '/^== jmsc200a stage 2 /{c=0} /^== stage 2 complete/{c=1} END{print c+0}' "$LOG" 2>/dev/null)" = 1 ]; then
	echo "stage 2: completed"
else
	echo "stage 2: NOT completed"
	no "stage 2 did not complete (send the log above instead)"
fi

echo "== Debian copy on cache"
ls -l "$P" 2>/dev/null | sed 's/^/  /'
[ -f "$D/user.conf" ] && echo "  your account: $(sed -n 's/^USER=//p' "$D/user.conf")" ||
	no "the account file user.conf is missing on cache"
for f in main-rootfs.tar.gz boot-ml.img fire.dtb; do
	[ -f "$P/$f" ] || no "missing on cache: $P/$f"
done
if [ -s "$D/snapshots.list" ]; then
	echo "  snapshots.list: present (Linux has run on this box)"
	no "Linux has already run on this box (snapshot list on cache)"
fi

echo "== userdata"
STATE=unknown
if [ ! -b "$UD" ]; then
	no "$UD missing"
elif grep -q " $UD " /proc/mounts; then
	no "$UD is mounted"
else
	mkdir -p "$C"
	if mount -t btrfs -o ro "$UD" "$C" 2>/dev/null; then
		if [ ! -d "$C/@" ]; then
			STATE=empty
			echo "  btrfs without @ (the first start did not begin unpacking)"
		elif [ -x "$C/@/sbin/init" ] && [ -e "$C/@/etc/jmsc200a-root" ]; then
			STATE=installed
			echo "  a complete Linux is installed"
		else
			STATE=partial
			echo "  btrfs with an incomplete @: $(du -sm "$C/@" 2>/dev/null | cut -f1) MiB unpacked"
		fi
		if [ -d "$C/@snapshots" ] && [ -n "$(ls -A "$C/@snapshots" 2>/dev/null)" ]; then
			no "userdata has snapshots: Linux has run on this box"
		fi
		umount "$C"
	else
		STATE=nofs
		echo "  not a mountable btrfs ($(blkid -o value -s TYPE "$UD" 2>/dev/null || echo unknown type))"
		no "userdata is not a mountable btrfs: this is not an interrupted first start"
	fi
fi
[ "$STATE" = installed ] && no "a complete Linux is already installed: start it with 'jmsc200a-boot linux' then 'reboot' (docs/RECOVERY.md, case A)"

if [ -n "$why" ]; then
	echo
	echo "RETRY NOT POSSIBLE here:$why"
	echo "Nothing was changed. Send this whole output with your issue."
	exit 1
fi
echo
echo "RETRY POSSIBLE: the first start was interrupted (userdata: $STATE)."
if [ "${1:-}" != retry ]; then
	echo "Status only; nothing was changed. To repeat the first start: sh $0 retry"
	exit 0
fi

echo "== checking the Debian copy on cache (up to a minute)"
for f in "$P"/main-rootfs.tar.gz "$P"/modules-*.tar.gz; do
	[ -f "$f" ] || continue
	gzip -t "$f" || { echo "REFUSED: $f is damaged; install again from Android (docs/RECOVERY.md, case C). Nothing was changed."; exit 1; }
done
echo "  intact"
echo
echo "This erases userdata (there is no complete Linux on it, and Android's data is"
echo "already gone) and restarts the box. The TV then shows ONLY the boot logo for"
echo "about 5 (server image) to 15 (Desktop image) minutes. DO NOT UNPLUG THE BOX."
printf 'Type RETRY to continue: '
read -r ans
[ "$ans" = RETRY ] || { echo "cancelled; nothing was changed"; exit 1; }

mkfs.btrfs -f -L jmsc200a "$UD" || { echo "mkfs.btrfs failed; boot counter unchanged, the rescue system starts again"; exit 1; }
"$E" set /dev/env linux_tries 0 || { echo "cannot reset the boot counter; run this tool again"; exit 1; }
echo "== $(date -u '+%F %T') first start repeated by rescue-retry-first-start.sh" >> "$LOG"
sync
echo "Restarting in 5 seconds. Leave the box on for at least 20 minutes."
sleep 5
reboot
