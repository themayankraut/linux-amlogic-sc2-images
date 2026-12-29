#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Rescue-system diagnostics. Runs after multi-user.target: collects failed
# units, network state and the boot journal into /var/log/jmsc200a-boot.log on
# the (persistent) rescue filesystem, and copies it to the inactive boot partition +56 MiB, where it
# can also be read from Android (the PC installer's --diagnose does that).
set -u
LOG=/var/log/jmsc200a-boot.log
BA=/dev/jmsc200a-boot

{
	echo "== jmsc200a rescue diagnostics $(date)"
	echo "== kernel: $(uname -r)"
	echo "== eMMC"
	/usr/local/sbin/jmsc200a-emmc-id 2>&1
	echo "== kernel parameters (main system only)"
	/usr/local/sbin/jmsc200a-env check /dev/env 2>&1 | grep -E '^(linux_args|kernel parameters):'
	cat /var/lib/jmsc200a/args-trial 2>/dev/null | sed 's/^/pending, previous: /'
	echo "== failed units"
	systemctl --failed --no-pager 2>&1 | head -20
	echo "== network"
	ip -4 addr 2>&1 | grep -vE ' lo |NOPREFIXROUTE' | head -10
	ip route 2>&1 | head -5
	echo "== listeners"
	ss -tln 2>&1 | head -10
	echo "== installer log (tail)"
	tail -40 /var/log/jmsc200a-install.log 2>/dev/null
	echo "== journal (tail)"
	journalctl -b --no-pager 2>&1 | tail -60
} > $LOG 2>&1

# The rescue system started completely: keep the next power-on on the rescue
# system (3) instead of moving on to Android (4), which would format userdata
# and erase Linux. Leaving the rescue system: jmsc200a-boot linux / rollback.
E=/usr/local/sbin/jmsc200a-env
if [ -x $E ] && [ "$($E get /dev/env linux_tries 2>/dev/null)" = 4 ]; then
	$E set /dev/env linux_tries 3 >> $LOG 2>&1 &&
		echo "rescue system OK: linux_tries 4 -> 3 (power-on starts the rescue system again)" >> $LOG
fi

if [ -b $BA ]; then
	dd if=/dev/zero bs=1024 count=1024 2>/dev/null | dd of=$BA bs=1M seek=56 conv=notrunc 2>/dev/null
	head -c 1048000 $LOG | dd of=$BA bs=1M seek=56 conv=notrunc 2>/dev/null
fi
sync
