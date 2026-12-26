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
# It notes the wanted session for jmsc200a-greetd-config and restarts greetd,
# which ends the current session and logs the autologin user into the other
# one. Only while automatic login is on (/etc/jmsc200a/no-autologin absent):
# without it the login screen stays in charge.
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
mkdir -p /run/jmsc200a
echo "$1" > /run/jmsc200a/next-session
# greetd runs its initial (automatic) session only when its runfile is absent
rm -f /run/greetd.run
# several switches in a row must not trip greetd's start limit (5 in 30 s)
systemctl reset-failed greetd.service 2>/dev/null || :
exec systemctl restart --no-block greetd.service
