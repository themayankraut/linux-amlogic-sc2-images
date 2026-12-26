#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Write /etc/greetd/config.toml before greetd starts (desktop image;
# greetd.service.d/50-jmsc200a.conf runs this as ExecStartPre).
#
# The user account is created at installation (uid 1000), after the image
# was built, so the autologin user can only be filled in on the box:
#   - at start-up the box logs in automatically into "LXQt (Wayland)"
#     (greetd initial_session, once per boot);
#   - after logging out, tuigreet shows the login screen, where the session
#     can be chosen: "LXQt (Wayland)" or "Kodi".
# No autologin: sudo touch /etc/jmsc200a/no-autologin
set -u
CONF=/etc/greetd/config.toml
user=$(getent passwd 1000 | cut -d: -f1)
# session list: only LXQt and Kodi (build-desktop.sh), else every Wayland session
sessions=/usr/local/share/jmsc200a/sessions
[ -d "$sessions" ] || sessions=/usr/share/wayland-sessions
greeter="tuigreet --time --remember --remember-session --asterisks --sessions $sessions --cmd startlxqtwayland"
{
	echo "# written by /usr/local/sbin/jmsc200a-greetd-config at every greetd start"
	echo "[terminal]"
	echo "vt = 7"
	echo
	echo "[default_session]"
	echo "command = \"$greeter\""
	echo "user = \"_greetd\""
	if [ -n "$user" ] && [ ! -e /etc/jmsc200a/no-autologin ]; then
		echo
		echo "[initial_session]"
		echo "command = \"startlxqtwayland\""
		echo "user = \"$user\""
	fi
} > "$CONF.new" && mv "$CONF.new" "$CONF"
exit 0
