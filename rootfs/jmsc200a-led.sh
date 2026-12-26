#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Front LED of the JMSC200A: green (green:status) and red (red:standby).
#   bootloader                  vendor (not touched)
#   booting   green heartbeat   Linux started, boot not confirmed yet (jmsc200a-boot-ok)
#   ok        green steady      running normally
#   update    green fast blink  update / installation running
#   rescue    red slow blink    rescue system
#   halt      red steady        clean shutdown (systemd-shutdown hook)
#   kernel panic: red fast blink, done by the kernel (panic indicator)
#
#   jmsc200a-led booting|ok|update|rescue|halt   show this state until "default"
#   jmsc200a-led default   show the normal state of this boot (forget the above)
#   jmsc200a-led apply     show the current state again (udev rule, button feedback)
#   jmsc200a-led ack       pinhole short press: one short blink, then the state again
#   jmsc200a-led hold      pinhole held 5 s: red fast blink
# systemd-shutdown runs it as /usr/lib/systemd/system-shutdown/jmsc200a-led
# with halt|poweroff|reboot|kexec. Never fails: no LED, no error.
PATH=/usr/sbin:/usr/bin:/sbin:/bin
G=/sys/class/leds/green:status
R=/sys/class/leds/red:standby
ST=/run/jmsc200a-led.state

w() { { printf '%s\n' "$2" > "$1"; } 2>/dev/null; }
led() { # LED off|on|heartbeat|timer [ON_MS OFF_MS]
	[ -d "$1" ] || return 0
	case $2 in
	off)	w "$1/trigger" none; w "$1/brightness" 0 ;;
	on)	w "$1/trigger" none; w "$1/brightness" "$(cat "$1/max_brightness" 2>/dev/null || echo 1)" ;;
	heartbeat) w "$1/trigger" heartbeat || led "$1" timer 100 900 ;;
	timer)	if w "$1/trigger" timer; then w "$1/delay_on" "$3"; w "$1/delay_off" "$4"
		else led "$1" on; fi ;;
	esac
	return 0
}
normal() { # state of this boot without overrides
	case " $(cat /proc/cmdline 2>/dev/null) " in
	*" jroot=cache "*) echo rescue ;;
	*) if [ -e /run/jmsc200a-boot-ok ]; then echo ok; else echo booting; fi ;;
	esac
}
current() { s=$(cat "$ST" 2>/dev/null); echo "${s:-$(normal)}"; }
show() {
	case $1 in
	booting) led $R off; led $G heartbeat ;;
	ok)	led $R off; led $G on ;;
	update)	led $R off; led $G timer 100 100 ;;
	rescue)	led $G off; led $R timer 500 500 ;;
	halt)	led $G off; led $R on ;;
	esac
}

case ${1:-} in
booting|ok|update|rescue)
	w "$ST" "$1"; show "$1" ;;
halt|poweroff|reboot|kexec)
	w "$ST" halt; show halt ;;
default)
	rm -f "$ST" 2>/dev/null; show "$(normal)" ;;
apply)
	show "$(current)" ;;
ack)
	# one short blink that is visible in every state: dark, flash, dark
	led $R off; led $G off; sleep 0.15; led $G on; sleep 0.2; led $G off; sleep 0.15
	show "$(current)" ;;
hold)
	led $G off; led $R timer 100 100 ;;
*)
	echo "usage: jmsc200a-led booting|ok|update|rescue|halt|default|apply|ack|hold" >&2
	exit 2 ;;
esac
exit 0
