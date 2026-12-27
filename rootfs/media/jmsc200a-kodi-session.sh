#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# "Kodi" session of the desktop image (chosen at the login screen; installed
# as /usr/local/bin/jmsc200a-kodi-session with a wayland-sessions entry).
# Kodi runs directly on the display (GBM/KMS, no compositor) and shows the
# hardware-decoded video through the GPU (EGL; see its guisettings.xml). Leaving Kodi
# (Power > Exit) returns to the desktop while automatic login is on
# (jmsc200a-switch-session), else to the login screen.
#
# Prefers the JMSC200A Kodi 22 build (/opt/jmsc200a-media, FFmpeg with the
# V4L2 request hwaccel, DRM PRIME zero-copy); falls back to Debian's Kodi 21
# (hardware decoding there only through VA-API / libva-v4l2-request).
export LIBVA_DRIVER_NAME=v4l2_request
# Audio: ALSA straight to hdmi:CARD=JMSC200A (bit-perfect passthrough with the
# IEC958 channel status set). PipeWire, if running for this user, releases the
# HDMI device when it is idle (suspend after a few seconds).
# Kodi's own crash restart loop (kodi-standalone) without a desktop around it
for k in /opt/jmsc200a-media/bin/kodi-standalone /usr/bin/kodi-standalone; do
	if [ -x "$k" ]; then
		rc=0
		"$k" --windowing=gbm --audio-backend=alsa "$@" || rc=$?
		# back to the desktop (greetd restart ends this session within seconds);
		# if that is not allowed, the session ends and the login screen appears
		if [ ! -e /etc/jmsc200a/no-autologin ] &&
			systemctl start --no-block jmsc200a-switch-session@lxqt.service 2>/dev/null; then
			sleep 30
		fi
		exit "$rc"
	fi
done
echo "jmsc200a-kodi-session: Kodi is not installed (sudo apt install kodi)" >&2
sleep 5
exit 1
