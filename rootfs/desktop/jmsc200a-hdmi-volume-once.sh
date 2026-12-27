#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Installed as /usr/local/bin/jmsc200a-hdmi-volume-once (Desktop image), started
# in the background by the labwc autostart at every login.
#
# Desktop programs (mpv, Firefox, ...) play through PipeWire, and WirePlumber
# starts a new HDMI output at 40 %, too quiet on a TV. The first time a user
# logs in, this sets the JMSC200A HDMI output to 100 % (0 dB), so the TV's own
# remote sets the level. WirePlumber then stores that volume for the HDMI route
# in ~/.local/state/wireplumber/default-routes; from then on this script finds
# the route there and does nothing, so the user's own volume changes stay.
# Only the HDMI output of the box's sound card (alsa_output.platform-sound...)
# is touched; Bluetooth headphones and other outputs never are. Kodi plays to
# ALSA directly and is not affected.
# Log: journalctl -t jmsc200a-hdmi-volume
set -eu
STATE=${XDG_STATE_HOME:-$HOME/.local/state}/wireplumber/default-routes
WAIT=${JMSC200A_HDMI_VOLUME_WAIT:-20}	# seconds to wait for PipeWire/WirePlumber
TAG=jmsc200a-hdmi-volume

# already stored for this user: the user's volume (or ours from the first login)
if [ -f "$STATE" ] && grep -q '^alsa_card\.platform-sound:output:hdmi-output' "$STATE"; then
	exit 0
fi

# sink ids from the Audio "Sinks:" section of 'wpctl status'
sink_ids() {
	wpctl status 2>/dev/null | awk '
		/^Audio/ { audio = 1; next }
		/^(Video|Settings)/ { audio = 0 }
		audio && /Sinks:/ { sinks = 1; next }
		audio && sinks && /(Sources|Filters|Streams):/ { sinks = 0 }
		sinks && match($0, /[0-9]+\. /) { print substr($0, RSTART, RLENGTH - 2) }'
}

# the HDMI output of the box's sound card: node.name alsa_output.platform-sound...
# with HDMI in its name or description
hdmi_sink() {
	for id in $(sink_ids); do
		props=$(wpctl inspect "$id" 2>/dev/null) || continue
		name=$(printf '%s\n' "$props" | sed -n 's/^[ *]*node\.name = "\(.*\)"$/\1/p')
		desc=$(printf '%s\n' "$props" | sed -n 's/^[ *]*node\.description = "\(.*\)"$/\1/p')
		case $name in
		alsa_output.platform-sound.*) ;;
		*) continue ;;
		esac
		if printf '%s %s\n' "$name" "$desc" | grep -qi hdmi; then
			echo "$id $name"
			return 0
		fi
	done
	return 1
}

i=0
while [ "$i" -lt "$WAIT" ]; do
	if found=$(hdmi_sink); then
		id=${found%% *}
		if wpctl set-volume "$id" 1.0; then
			logger -t "$TAG" "first login: HDMI output ${found#* } (id $id) set to 100 %" || :
		else
			logger -t "$TAG" "could not set the volume of HDMI output ${found#* } (id $id)" || :
		fi
		exit 0
	fi
	i=$((i + 1))
	sleep 1
done
logger -t "$TAG" "no HDMI output of the sound card within $WAIT s; volume left unchanged" || :
exit 0
