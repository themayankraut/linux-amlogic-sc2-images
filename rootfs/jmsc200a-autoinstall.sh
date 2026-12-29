#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Rescue system first-boot hook for the installer. Runs only when stage 1 left
# the marker on the cache partition; consumes the marker (one attempt) and runs
# jmsc200a-stage2, which prepares userdata and restarts the box into the
# fresh-install boot. Output goes to the console (TV), the journal and
# /var/log/jmsc200a-install.log; on failure the log is also copied to
# the inactive boot partition +56 MiB so the PC installer can read it from Android.
M=/var/lib/jmsc200a/auto-install
LOG=/var/log/jmsc200a-install.log
[ -f "$M" ] || exit 0
rm -f "$M"
sync
echo "== jmsc200a stage 2 $(date)" >> "$LOG"
/usr/local/sbin/jmsc200a-emmc-id >> "$LOG" 2>&1
/usr/local/sbin/jmsc200a-stage2 /var/lib/jmsc200a/payload 2>&1 | tee -a "$LOG"
# stage 2 reboots on success; reaching this line means it stopped
echo "STAGE2 FAILED (see above)" | tee -a "$LOG"
if [ -b /dev/jmsc200a-boot ]; then
	dd if=/dev/zero bs=1024 count=1024 2>/dev/null | dd of=/dev/jmsc200a-boot bs=1M seek=56 conv=notrunc 2>/dev/null
	{ echo "JMSC200A-INSTALL-LOG"; tail -c 1000000 "$LOG"; } | dd of=/dev/jmsc200a-boot bs=1M seek=56 conv=notrunc 2>/dev/null
fi
sync
exit 1
