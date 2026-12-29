#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# One LXQt desktop on the TV (Desktop image; installed as
# /usr/local/bin/jmsc200a-lxqt-desktop and started by ~/.config/labwc/autostart).
#
# 1. Background: swaybg with the wallpaper of the LXQt desktop (pcmanfm-qt,
#    profile "lxqt": Wallpaper, WallpaperMode, BgColor), so the screen looks
#    the same before the desktop icons appear at login, and if they are missing.
# 2. Desktop icons: the LXQt desktop (pcmanfm-qt --desktop) quits when the
#    compositor has no display: labwc refuses its layer surface, Qt closes the
#    last window and the program ends with status 0, which lxqt-session does
#    not restart. That happens when the session starts without a monitor and
#    when the monitor is unplugged. Whenever a display is lit and lxqt-session
#    no longer runs its "Desktop" module, this asks lxqt-session to start it
#    again (D-Bus org.lxqt.session startModule), at most 5 times in 10 minutes.
#    Not when "Desktop" is switched off in LXQt's Session Settings.
# It ends together with the compositor (when swaybg ends).
# Desktop icons not restarted: sudo touch /etc/jmsc200a/no-desktop-keeper
#
# Keyboard shortcuts of the TV desktop (labwc rc.xml) also call it:
#   jmsc200a-lxqt-desktop menu    open/close the LXQt main menu (Super): the
#                                 panel's menu shortcut over D-Bus, as LXQt's
#                                 'lxqt-qdbus openmenu'; lxqt-runner if the
#                                 panel has no menu
#   jmsc200a-lxqt-desktop focus   after Super+D minimized all windows: make
#                                 sure the desktop icons get the keyboard. With
#                                 the image's labwc (0.8.3-1jmsc*) labwc does
#                                 that itself; with any other labwc the desktop
#                                 is restarted (a new desktop gets the focus)
set -u
TAG=jmsc200a-lxqt-desktop
MODULE=lxqt-desktop.desktop
PROFILE=lxqt
CONF=${JMSC200A_LXQT_CONF:-/etc/jmsc200a}
SYS=${JMSC200A_LXQT_SYS:-/sys/class/drm}
INTERVAL=${JMSC200A_LXQT_INTERVAL:-2}
MAX=5        # module starts ...
WINDOW=600   # ... within this many seconds
CFG=${XDG_CONFIG_HOME:-$HOME/.config}

log() { logger -t "$TAG" -- "$*" 2>/dev/null || echo "$TAG: $*" >&2; }
now() { cut -d. -f1 /proc/uptime; }

# settings files of the LXQt desktop, most important first
settings_files() {
	echo "$CFG/pcmanfm-qt/$PROFILE/settings.conf"
	dirs=${XDG_CONFIG_DIRS:-/etc/xdg}
	old_ifs=$IFS; IFS=:
	for d in $dirs; do
		[ -n "$d" ] && echo "$d/pcmanfm-qt/$PROFILE/settings.conf"
	done
	IFS=$old_ifs
	echo "/usr/share/pcmanfm-qt/$PROFILE/settings.conf"
}

# value of key $1 in section [Desktop] of the first settings file that has it
desktop_setting() {
	settings_files | while read -r f; do
		[ -r "$f" ] || continue
		v=$(awk -v key="$1" '
			/^\[/ { sec = $0; next }
			sec == "[Desktop]" && index($0, key "=") == 1 {
				print substr($0, length(key) + 2); found = 1; exit
			}
			END { exit !found }' "$f") || continue
		# QSettings quotes values with special characters
		case "$v" in \"*\") v=${v#\"}; v=${v%\"} ;; esac
		printf '%s\n' "$v"
		break
	done
}

# swaybg arguments for the LXQt desktop's wallpaper
background_args() {
	img=$(desktop_setting Wallpaper)
	mode=$(desktop_setting WallpaperMode)
	color=$(desktop_setting BgColor)
	case "$color" in
	\#[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]) ;;
	*) color='#000000' ;;
	esac
	case "$mode" in
	stretch|fit|center|tile) ;;
	zoom) mode=fill ;;
	color) img= ;;
	*) mode=stretch ;;
	esac
	if [ -n "$img" ] && [ -r "$img" ]; then
		printf '%s\n' -c "$color" -i "$img" -m "$mode"
	else
		printf '%s\n' -c "$color" -m solid_color
	fi
}

lit() {
	for f in "$SYS"/card*-*/enabled; do
		[ -r "$f" ] || continue
		read -r v < "$f" || continue
		[ "$v" = enabled ] && return 0
	done
	return 1
}

# switched off in LXQt's Session Settings (user autostart entry Hidden=true)
desktop_disabled() {
	f=$CFG/autostart/$MODULE
	[ -r "$f" ] && grep -qi '^Hidden=true' "$f"
}

session_dbus() {  # method [args...]
	if [ -n "${JMSC200A_LXQT_DBUS:-}" ]; then
		"$JMSC200A_LXQT_DBUS" "$@"
		return
	fi
	m=$1; shift
	if [ "$m" = listModules ]; then
		dbus-send --session --print-reply --dest=org.lxqt.session /LXQtSession \
			"org.lxqt.session.$m" "$@"
	else
		# startModule has no reply (Q_NOREPLY): do not wait for one
		dbus-send --session --type=method_call --dest=org.lxqt.session /LXQtSession \
			"org.lxqt.session.$m" "$@"
	fi
}

panel_dbus() {  # path method
	if [ -n "${JMSC200A_LXQT_PANEL_DBUS:-}" ]; then
		"$JMSC200A_LXQT_PANEL_DBUS" "$@"
		return
	fi
	# lxqt-panel owns org.kde.StatusNotifierWatcher (status notifier plugin)
	dbus-send --session --print-reply --dest=org.kde.StatusNotifierWatcher "$1" "$2"
}

open_menu() {
	# the panel's menu plugins register /global_key_shortcuts/panel/<group>/show_hide
	nodes=$(panel_dbus /global_key_shortcuts/panel org.freedesktop.DBus.Introspectable.Introspect \
		2>/dev/null | grep -o 'node name="[^"]*"' | sed 's/^node name="//; s/"$//')
	for n in $nodes; do
		case "$n" in
		fancymenu|fancymenu[0-9]*|mainmenu|mainmenu[0-9]*)
			panel_dbus "/global_key_shortcuts/panel/$n/show_hide" \
				org.lxqt.global_key_shortcuts.client.activated >/dev/null 2>&1 && return 0
			;;
		esac
	done
	log "no LXQt panel menu reachable over D-Bus: starting lxqt-runner instead"
	exec lxqt-runner
}

labwc_has_focus_fix() {
	v=$(dpkg-query -W -f '${Version}' labwc 2>/dev/null) || return 1
	case "$v" in *jmsc*) return 0 ;; esac
	return 1
}

focus_desktop() {
	labwc_has_focus_fix && return 0
	session_dbus listModules 2>/dev/null | grep -q "\"$MODULE\"" || return 0
	desktop_disabled && return 0
	session_dbus stopModule "string:$MODULE" >/dev/null 2>&1 || return 0
	n=0
	while [ "$n" -lt 10 ] && session_dbus listModules 2>/dev/null | grep -q "\"$MODULE\""; do
		sleep 0.3; n=$((n + 1))
	done
	session_dbus startModule "string:$MODULE" >/dev/null 2>&1
}

case "${1:-}" in
menu) open_menu; exit 0 ;;
focus) focus_desktop; exit 0 ;;
"") ;;
*) echo "usage: jmsc200a-lxqt-desktop [menu|focus]" >&2; exit 2 ;;
esac

# 1. background (one swaybg argument per line: file names may have spaces)
old_ifs=$IFS
IFS='
'
set -f
# shellcheck disable=SC2046 # split on newlines only, no globbing
set -- $(background_args)
set +f
IFS=$old_ifs
log "background: swaybg $*"
bg=
if command -v swaybg >/dev/null 2>&1; then
	swaybg "$@" >/dev/null 2>&1 &
	bg=$!
fi
alive() {
	if [ -n "$bg" ]; then
		kill -0 "$bg" 2>/dev/null
	else
		[ -S "${XDG_RUNTIME_DIR:-/nonexistent}/${WAYLAND_DISPLAY:-none}" ]
	fi
}

# 2. desktop icons
miss=0
starts=
gave_up=
while alive; do
	sleep "$INTERVAL"
	[ -e "$CONF/no-desktop-keeper" ] && continue
	if ! lit || desktop_disabled; then
		miss=0
		continue
	fi
	# lxqt-session not (yet) reachable: nothing to decide
	modules=$(session_dbus listModules 2>/dev/null) || { miss=0; continue; }
	case "$modules" in
	*\""$MODULE"\"*) miss=0; continue ;;
	esac
	# missing twice in a row (lxqt-session may be starting it right now)
	miss=$((miss + 1))
	[ "$miss" -ge 2 ] || continue
	miss=0
	t=$(now)
	recent=
	for s in $starts; do
		[ $((t - s)) -lt "$WINDOW" ] && recent="$recent $s"
	done
	starts=$recent
	# shellcheck disable=SC2086 # count the start times
	set -- $starts
	if [ "$#" -ge "$MAX" ]; then
		[ -n "$gave_up" ] || log "the LXQt desktop ended $MAX times in $WINDOW s; not starting it again for now"
		gave_up=1
		continue
	fi
	gave_up=
	starts="$starts $t"
	log "a display is lit and the LXQt desktop is not running: starting it"
	session_dbus startModule "string:$MODULE" >/dev/null 2>&1 ||
		log "lxqt-session did not take the request"
done
exit 0
