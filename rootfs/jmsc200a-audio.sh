#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Connect the JMSC200A audio path to HDMI: memory reader FRDDR_A -> TDM
# output B -> HDMI transmitter. Called by udev when the sound card appears
# (91-jmsc200a-audio.rules), so HDMI sound works without manual mixer setup.
# Only the routing is set; volumes and mutes stay as saved by alsactl.
#   jmsc200a-audio [CARD]
card=${1:-JMSC200A}
rc=0
set_ctl() {
	amixer -q -c "$card" sset "$1" "$2" 2>/dev/null || {
		logger -t jmsc200a-audio "could not set '$1' to '$2' on card $card"
		rc=1
	}
}
set_ctl 'FRDDR_A SINK 1 SEL' 'OUT 1'
set_ctl 'FRDDR_A SRC 1 EN' 'on'
set_ctl 'TDMOUT_B SRC SEL' 'IN 0'
set_ctl 'TOHDMITX I2S SRC' 'I2S B'
set_ctl 'TOHDMITX' 'on'
exit $rc
