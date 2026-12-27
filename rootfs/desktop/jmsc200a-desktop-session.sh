#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# "LXQt (Wayland)" session of the Desktop image (installed as
# /usr/local/bin/jmsc200a-desktop-session): the automatic login of greetd and
# the LXQt entry of the login screen run this instead of startlxqtwayland.
#
#  - The messages of labwc and LXQt go to the journal
#    (journalctl -b -t jmsc200a-desktop) instead of the VT, where nobody can
#    read them.
#  - If the desktop ends by a crash (labwc killed by a signal, or failing with
#    an error), it is started again in the same login, at most 3 times in
#    2 minutes; a normal logout (exit status 0) ends the session as before.
# Off (plain startlxqtwayland, no restart): sudo touch /etc/jmsc200a/no-desktop-restart
set -u
TAG=jmsc200a-desktop
CMD=${JMSC200A_DESKTOP_CMD:-startlxqtwayland}
CONF=${JMSC200A_DESKTOP_CONF:-/etc/jmsc200a}
MAX=3       # restarts ...
WINDOW=120  # ... within this many seconds
log() { logger -t "$TAG" -- "$*" 2>/dev/null || echo "$TAG: $*" >&2; }
now() { cut -d. -f1 /proc/uptime; }
hdmi() {
	for c in /sys/class/drm/card*-HDMI-A-*; do
		[ -d "$c" ] || continue
		printf '%s=%s/%s/%s ' "${c##*-HDMI-}" "$(cat "$c/status" 2>/dev/null)" \
			"$(cat "$c/enabled" 2>/dev/null)" "$(grep -c . "$c/modes" 2>/dev/null)"
	done
}

log "start: session ${XDG_SESSION_ID:-none} vt ${XDG_VTNR:-?} runtime ${XDG_RUNTIME_DIR:-none} hdmi $(hdmi)"
if [ -z "${XDG_RUNTIME_DIR:-}" ] || [ ! -d "${XDG_RUNTIME_DIR:-/nonexistent}" ]; then
	# pam_systemd is optional in Debian's PAM stack: if logind refused the
	# login (e.g. "Already occupied by a session"), the session runs without
	# a runtime directory and labwc cannot start; a restart cannot help
	log "no XDG_RUNTIME_DIR: logind did not register this login; the desktop cannot start"
fi

if [ -e "$CONF/no-desktop-restart" ]; then
	exec "$CMD"
fi

child=
stopping=
forward() {
	stopping=1
	[ -n "$child" ] && kill "-$1" "$child" 2>/dev/null
}
# greetd ends the session with SIGTERM to this process: pass it on to labwc
# (SIGINT as SIGTERM: background commands of sh start with SIGINT ignored)
trap 'forward TERM' TERM
trap 'forward TERM' INT
trap 'forward HUP' HUP

starts=
while :; do
	t0=$(now)
	if command -v systemd-cat >/dev/null 2>&1; then
		systemd-cat -t "$TAG" "$CMD" &
	else
		"$CMD" &
	fi
	child=$!
	rc=0
	# wait returns early (> 128) when a trapped signal arrives: wait again
	while :; do
		wait "$child" && rc=0 || rc=$?
		kill -0 "$child" 2>/dev/null || break
	done
	child=
	t1=$(now)
	log "desktop ended: status $rc after $((t1 - t0)) s, hdmi $(hdmi)"
	[ -n "$stopping" ] && exit "$rc"
	[ "$rc" -eq 0 ] && exit 0
	[ -n "${XDG_RUNTIME_DIR:-}" ] || exit "$rc"
	# keep the start times of the last WINDOW seconds
	recent=
	for s in $starts; do
		[ $((t1 - s)) -lt "$WINDOW" ] && recent="$recent $s"
	done
	starts="$recent $t1"
	# shellcheck disable=SC2086 # split the list of start times on purpose
	set -- $starts
	if [ "$#" -gt "$MAX" ]; then
		log "desktop failed $# times in $WINDOW s: giving up (login screen)"
		exit "$rc"
	fi
	log "desktop crashed (status $rc): starting it again"
	sleep 2
	[ -n "$stopping" ] && exit "$rc"
done
