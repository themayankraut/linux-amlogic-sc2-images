#!/bin/sh
# Rescue system: an unconfirmed trial kernel (jmsc200a-kernel install) or unconfirmed kernel
# parameters (jmsc200a-kernel args) did not finish booting, so restore the good kernel to the
# inactive boot partition and/or the previous parameters, clear the trial state, reset the boot
# counter and restart. Runs once at every rescue boot; does nothing when nothing is pending.
D=/var/lib/jmsc200a
GOOD=$D/good-kernel/boot-ml.img
BA=/dev/jmsc200a-boot
ENVTOOL=/usr/local/sbin/jmsc200a-env
LOG=/var/log/jmsc200a-trial.log

log() { echo "jmsc200a-trial-repair: $*"; echo "$(date -u) $*" >> "$LOG" 2>/dev/null; }

[ -f "$D/kernel-trial" ] || [ -f "$D/args-trial" ] || exit 0

restart() {
	if [ -x "$ENVTOOL" ]; then
		"$ENVTOOL" set /dev/env linux_tries 0 >> "$LOG" 2>&1 || log "could not reset linux_tries"
	fi
	log "$1; rebooting"
	sync
	sleep 2
	reboot
	exit 0
}

# kernel parameters first: the previous (last confirmed) ones, checked again by jmsc200a-env
if [ -f "$D/args-trial" ]; then
	prev=$(head -n 1 "$D/args-trial")
	log "kernel parameters '$("$ENVTOOL" get /dev/env linux_args 2>/dev/null)' were not confirmed; restoring '${prev}'"
	if ! "$ENVTOOL" set /dev/env linux_args "$prev" >> "$LOG" 2>&1; then
		log "could not restore the kernel parameters; not rebooting"; exit 1
	fi
	rm -f "$D/args-trial" "$D/args-trial.new"
	sync
	[ -f "$D/kernel-trial" ] || restart "previous kernel parameters restored"
fi

log "trial kernel $(cat "$D/kernel-trial") was not confirmed; restoring the good kernel"
if [ ! -b "$BA" ]; then log "no $BA; cannot restore"; exit 1; fi
[ "$(readlink "$BA")" = "/dev/$("$ENVTOOL" inactive /dev/env)" ] ||
	{ log "boot slot mismatch"; exit 1; }
if [ ! -f "$GOOD" ]; then log "good kernel missing"; exit 1; fi
if ! head -c 8 "$GOOD" | grep -q 'ANDROID!'; then log "good kernel has a bad header"; exit 1; fi
sz=$(stat -c %s "$GOOD")
if [ "$sz" -le 4096 ] || [ "$sz" -gt $((24 * 1024 * 1024)) ]; then log "good kernel size $sz invalid"; exit 1; fi
if ! dd if="$GOOD" of=$BA bs=1M seek=24 conv=notrunc 2>/dev/null; then log "write failed"; exit 1; fi
sync
md=$(dd if=$BA bs=1M skip=24 count=25 2>/dev/null | head -c "$sz" | md5sum | cut -d' ' -f1)
if [ "$md" != "$(md5sum < "$GOOD" | cut -d' ' -f1)" ]; then log "readback mismatch; not rebooting"; exit 1; fi
# the good kernel's device tree back to 48 MiB (the trial may have replaced it)
GOODDT=$D/good-kernel/fire.dtb
if [ -f "$GOODDT" ]; then
	dsz=$(stat -c %s "$GOODDT")
	if [ "$dsz" -le 64 ] || [ "$dsz" -gt $((256 * 1024)) ] ||
	   [ "$(od -An -tx1 -N4 "$GOODDT" | tr -d ' \n')" != d00dfeed ]; then
		log "good device tree invalid; not rebooting"; exit 1
	fi
	if ! dd if="$GOODDT" of=$BA bs=1M seek=48 conv=notrunc 2>/dev/null; then log "device tree write failed"; exit 1; fi
	sync
	echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
	dmd=$(dd if=$BA bs=1M skip=48 count=1 2>/dev/null | head -c "$dsz" | md5sum | cut -d' ' -f1)
	if [ "$dmd" != "$(md5sum < "$GOODDT" | cut -d' ' -f1)" ]; then log "device tree readback mismatch; not rebooting"; exit 1; fi
	log "good device tree restored ($dmd, $dsz bytes)"
elif [ "$(wc -w < "$D/kernel-trial")" -ge 4 ]; then
	log "trial had a device tree but no good device tree is on cache; not rebooting"; exit 1
fi
rm -f "$D/kernel-trial" "$D/trial.img" "$D/trial.dtb" "$D/kernel-trial.new"
sync
restart "good kernel restored ($md, $sz bytes)"
