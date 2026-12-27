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
#     can be chosen: "LXQt (Wayland)" or "Kodi";
#   - "Kodi" in the LXQt menu and leaving Kodi switch sessions without the
#     login screen (jmsc200a-switch-session, /run/jmsc200a/next-session).
# Start in Kodi instead of the desktop: echo kodi | sudo tee /etc/jmsc200a/autologin-session
# (leaving Kodi still goes to the desktop; back: sudo rm /etc/jmsc200a/autologin-session).
# No autologin: sudo touch /etc/jmsc200a/no-autologin
set -u
CONF=/etc/greetd/config.toml
user=$(getent passwd 1000 | cut -d: -f1)
# session list: only LXQt and Kodi (build-desktop.sh), else every Wayland session
sessions=/usr/local/share/jmsc200a/sessions
[ -d "$sessions" ] || sessions=/usr/share/wayland-sessions
# the desktop: startlxqtwayland through jmsc200a-desktop-session (messages in
# the journal, started again after a crash); fallback for older images
desktop=/usr/local/bin/jmsc200a-desktop-session
[ -x "$desktop" ] || desktop=startlxqtwayland
greeter="tuigreet --time --remember --remember-session --asterisks --sessions $sessions --cmd $desktop"
# automatic session of this start: the desktop, or Kodi when chosen in
# /etc/jmsc200a/autologin-session, or what jmsc200a-switch-session asked for once
# (menu "Kodi" in LXQt -> kodi; leaving Kodi -> lxqt), which wins over both
kodi=/usr/local/bin/jmsc200a-kodi-session
boot=/etc/jmsc200a/autologin-session
initial=$desktop
if [ -r "$boot" ] && [ "$(tr -d '[:space:]' < "$boot")" = kodi ] && [ -x "$kodi" ]; then
	initial=$kodi
fi
if [ -f /run/jmsc200a/next-session ]; then
	if [ "$(cat /run/jmsc200a/next-session)" = kodi ]; then initial=$kodi; else initial=$desktop; fi
	rm -f /run/jmsc200a/next-session
fi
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
		echo "command = \"$initial\""
		echo "user = \"$user\""
	fi
} > "$CONF.new" && mv "$CONF.new" "$CONF"
exit 0
