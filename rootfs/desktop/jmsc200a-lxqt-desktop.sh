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
