#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Switch the TV between the desktop and Kodi without the login screen
# (Desktop image; installed as /usr/local/sbin/jmsc200a-switch-session and run
# as root by jmsc200a-switch-session@kodi|lxqt.service).
#
#   menu "Kodi" in LXQt:   systemctl start jmsc200a-switch-session@kodi.service
#   leaving Kodi:          jmsc200a-kodi-session starts ...@lxqt.service
#
# The desktop user may start these two units without a password from the
# active local session (/etc/polkit-1/rules.d/50-jmsc200a-switch-session.rules).
# It notes the wanted session for jmsc200a-greetd-config, stops greetd, waits
# until the session on the TV has really ended, then starts greetd, which logs
# the autologin user into the other session. Only while automatic login is on
# (/etc/jmsc200a/no-autologin absent): without it the login screen stays in
# charge.
#
# Why wait: greetd only sends SIGTERM to the session program and exits at once,
# and logind leaves the rest of a session running (KillUserProcesses=no). A new
# session started meanwhile on the same VT finds the display (DRM master), the
# seat (seatd) or the VT (logind: "Already occupied by a session") still taken;
# Kodi itself never gets a signal when its session ends this way and keeps the
# display for good.
set -eu
case "${1:-}" in
kodi|lxqt) ;;
*) echo "usage: jmsc200a-switch-session kodi|lxqt" >&2; exit 2 ;;
esac
if [ -e /etc/jmsc200a/no-autologin ]; then
	echo "jmsc200a-switch-session: automatic login is off; use the login screen" >&2
	exit 1
fi
getent passwd 1000 >/dev/null || { echo "jmsc200a-switch-session: no desktop user" >&2; exit 1; }

log() { echo "jmsc200a-switch-session: $*"; }

# logind sessions that greetd runs on the TV (seat0): the desktop, Kodi or the
# login screen; SSH sessions are not touched
tv_sessions() {
	loginctl list-sessions --no-legend 2>/dev/null | while read -r id _rest; do
		[ -n "$id" ] || continue
		svc=$(loginctl show-session "$id" -p Service --value 2>/dev/null) || continue
		seat=$(loginctl show-session "$id" -p Seat --value 2>/dev/null) || continue
		case "$svc" in
		greetd|greetd-greeter) [ "$seat" = seat0 ] && echo "$id" ;;
		esac
	done
}

# wait up to $1 seconds until no TV session is left
wait_tv_sessions_gone() {
	n=$(($1 * 4))
	while [ "$n" -gt 0 ]; do
		[ -z "$(tv_sessions)" ] && return 0
		sleep 0.25
		n=$((n - 1))
	done
	[ -z "$(tv_sessions)" ]
}

mkdir -p /run/jmsc200a
echo "$1" > /run/jmsc200a/next-session
# greetd runs its initial (automatic) session only when its runfile is absent
rm -f /run/greetd.run

# 1. greetd: SIGTERM to the session program, then it exits (no waiting there)
systemctl stop greetd.service 2>/dev/null || :
# 2. end what is left of the TV sessions (Kodi, desktop programs)
ids=$(tv_sessions)
if [ -n "$ids" ]; then
	for id in $ids; do
		loginctl terminate-session "$id" 2>/dev/null || :
	done
	if ! wait_tv_sessions_gone 12; then
		left=$(tv_sessions | tr '\n' ' ')
		log "session(s) $left still running after 12 s, killing them"
		for id in $left; do
			loginctl kill-session --signal=SIGKILL "$id" 2>/dev/null || :
		done
		wait_tv_sessions_gone 5 ||
			log "session(s) $(tv_sessions | tr '\n' ' ')still there; starting anyway"
	fi
fi
# diagnostics only: a DRM master left now belongs to something outside the
# TV session (the new desktop would then get no picture)
for c in /sys/kernel/debug/dri/*/clients; do
	[ -r "$c" ] || continue
	awk 'NR > 1 && $4 == "y" { found = 1; print "jmsc200a-switch-session: DRM master still held by " $1 " (pid " $2 ")" }
	     END { exit 0 }' "$c" 2>/dev/null || :
done
# 3. the other session: several switches in a row must not trip greetd's
# start limit (5 in 30 s)
systemctl reset-failed greetd.service 2>/dev/null || :
log "starting the $1 session"
exec systemctl start --no-block greetd.service
