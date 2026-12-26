#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Choose what the box's OTG USB port does (the port that is NOT the blue USB 3
# port). Only this port can work as a USB device; the blue port is host only.
#
#   jmsc200a-usb-mode host     USB sticks, keyboards, ... (default)
#   jmsc200a-usb-mode device   USB network to a PC: box usb0 = 10.55.0.1/24,
#                              PC gets 10.55.0.10-30 by DHCP if dnsmasq is
#                              installed (otherwise set 10.55.0.2/24 on the PC),
#                              plus a serial console (ttyGS0 / COM port)
#   jmsc200a-usb-mode status   show the saved and the current mode
#   jmsc200a-usb-mode apply    apply the saved mode (jmsc200a-usb-mode.service)
#
# host/device take effect at once and are saved in /etc/jmsc200a/usb-mode.
# Only touches /sys (USB role switch, configfs gadget) and the usb0 address;
# never the boot environment, the bootloader or partitions.
set -uo pipefail
CONF=/etc/jmsc200a/usb-mode
SWITCH=fe03a000.usb-role-switch
G=/sys/kernel/config/usb_gadget/jmsc200a
ADDR=10.55.0.1/24
DHCP_UNIT=jmsc200a-usb-dhcp
UDC_NAME=fdd00000.usb
WAIT=20

say() { echo "usb-mode: $*"; }
die() { echo "usb-mode: $*" >&2; exit 1; }

role_file() {
	local f=/sys/class/usb_role/$SWITCH/role
	[[ -e $f ]] || f=$(ls -d /sys/class/usb_role/*usb-role-switch/role 2>/dev/null | head -1)
	[[ -n $f && -e $f ]] && echo "$f"
}
# the USB glue and DWC2 are modules loaded by udev: wait for them at boot
wait_for() { # TEST-FUNCTION
	local i
	for ((i = 0; i < WAIT; i++)); do "$1" >/dev/null && return 0; sleep 1; done
	"$1" >/dev/null
}
# the device controller (DWC2) of the OTG port; the SoC has no other UDC
udc() {
	[[ -e /sys/class/udc/$UDC_NAME ]] && { echo "$UDC_NAME"; return 0; }
	ls /sys/class/udc 2>/dev/null | head -1 | grep .
}
udc_function() { # UDC: name of the gadget driver bound to it, empty if none
	local f=/sys/class/udc/$1/function
	[[ -r $f ]] && tr -d '\n' < "$f"
	return 0
}
cur_role() { local f; f=$(role_file) && cat "$f"; }

# Host mode must not leave any gadget bound to the port's device controller:
# a bound gadget switches DWC2 on and connects it (D+ pull-up) on the same
# PHY that the host controller is using, and USB devices then fail to
# enumerate there (descriptor read errors -110). Unbind every configfs gadget
# on it, ours and other ones (their configuration stays); refuse if
# something else (a legacy g_* gadget module) still holds it.
release_udc() {
	local u g fn
	u=$(udc) || return 0          # no DWC2 loaded: nothing can be bound
	for g in /sys/kernel/config/usb_gadget/*/UDC; do
		[[ -e $g && $(cat "$g" 2>/dev/null) == "$u" ]] || continue
		if [[ $g == "$G/UDC" ]]; then
			echo "" > "$g" || die "cannot unbind our gadget from $u"
		else
			say "unbinding gadget ${g%/UDC} from $u (host mode; its configuration is kept)"
			echo "" > "$g" || die "cannot unbind gadget ${g%/UDC} from $u; host mode not set"
		fi
	done
	local i
	for ((i = 0; i < 20; i++)); do   # unbinding is synchronous; allow 2 s anyway
		fn=$(udc_function "$u")
		[[ -z $fn ]] && break
		sleep 0.1
	done
	[[ -z $fn ]] || die "$u is still used by the gadget driver '$fn' (a g_* module?). Unload it (modprobe -r) and run 'jmsc200a-usb-mode host' again; the port was not changed."
}
saved() {
	local m
	[[ -r $CONF ]] && m=$(tr -d ' \t\r\n' < "$CONF") || m=
	case "$m" in host|device) echo "$m" ;; *) echo host ;; esac
}
save() {
	mkdir -p "${CONF%/*}"
	printf '%s\n' "$1" > "$CONF.tmp" && mv -f "$CONF.tmp" "$CONF" || die "cannot save $CONF"
}

set_role() { # host|device
	local f cur
	f=$(wait_for role_file && role_file) || die "no USB role switch (/sys/class/usb_role/$SWITCH; dwc3-meson-g12a not loaded?)"
	cur=$(cat "$f")
	[[ $cur == "$1" ]] && return 0
	echo "$1" > "$f" || die "could not set the OTG port to $1"
	say "OTG port: $cur -> $1"
}

gadget_down() {
	systemctl stop "$DHCP_UNIT.service" 2>/dev/null
	systemctl stop serial-getty@ttyGS0.service 2>/dev/null
	[[ -d $G ]] || return 0
	[[ -n $(cat "$G/UDC" 2>/dev/null) ]] && echo "" > "$G/UDC"
	rm -f "$G"/configs/c.1/ncm.usb0 "$G"/configs/c.1/acm.GS0
	rmdir "$G"/configs/c.1/strings/0x409 "$G"/configs/c.1 \
		"$G"/functions/ncm.usb0 "$G"/functions/acm.GS0 "$G"/strings/0x409 "$G" 2>/dev/null
	[[ -d $G ]] && { say "warning: could not remove $G completely"; return 1; }
	say "USB network gadget removed"
}

gadget_up() {
	local u base tail other ifname dhcp user
	u=$(wait_for udc && udc) || die "no USB device controller (dwc2 module not loaded?)"
	modprobe libcomposite 2>/dev/null
	mountpoint -q /sys/kernel/config || mount -t configfs none /sys/kernel/config ||
		die "cannot mount configfs"
	# another gadget (for example a developer's own) already owns the controller
	for other in /sys/kernel/config/usb_gadget/*/UDC; do
		[[ -e $other && $other != "$G/UDC" && $(cat "$other") == "$u" ]] &&
			{ say "$u is used by gadget ${other%/UDC}; leaving it alone"; return 0; }
	done
	if [[ ! -d $G ]]; then
		# stable locally administered MACs from the Ethernet MAC
		base=$(cat /sys/class/net/end0/address 2>/dev/null || cat /sys/class/net/eth0/address 2>/dev/null)
		[[ $base =~ ^([0-9a-f]{2}:){5}[0-9a-f]{2}$ ]] ||
			base=$(md5sum /etc/machine-id 2>/dev/null | sed 's/\(..\)/\1:/g' | cut -c1-17)
		tail=${base#*:*:*:}
		mkdir -p "$G/strings/0x409" "$G/functions/ncm.usb0" "$G/functions/acm.GS0" \
			"$G/configs/c.1/strings/0x409" || die "cannot create the gadget"
		echo 0x1d6b > "$G/idVendor"      # Linux Foundation
		echo 0x0104 > "$G/idProduct"     # Multifunction Composite Gadget
		echo 0x0100 > "$G/bcdDevice"
		echo 0x0200 > "$G/bcdUSB"
		echo "JMSC200A Linux"            > "$G/strings/0x409/manufacturer"
		echo "Jio JMSC200A USB network"  > "$G/strings/0x409/product"
		echo "02:4a:4f:$tail" > "$G/functions/ncm.usb0/dev_addr"
		echo "06:4a:4f:$tail" > "$G/functions/ncm.usb0/host_addr"
		echo "NCM network + serial console" > "$G/configs/c.1/strings/0x409/configuration"
		echo 250 > "$G/configs/c.1/MaxPower"
		ln -s "$G/functions/ncm.usb0" "$G/configs/c.1/"
		ln -s "$G/functions/acm.GS0" "$G/configs/c.1/"
	fi
	# the role switch must already route the PHY to DWC2: never bind in host mode
	[[ $(cur_role) == device ]] || die "the OTG port is not in device mode; not binding the gadget"
	[[ -n $(cat "$G/UDC") ]] || echo "$u" > "$G/UDC" || die "cannot bind the gadget to $u"
	ifname=$(cat "$G/functions/ncm.usb0/ifname" 2>/dev/null)
	[[ -n $ifname && -e /sys/class/net/$ifname ]] || die "no network interface from the gadget"
	# NetworkManager leaves usb0 alone (/etc/NetworkManager/conf.d/50-jmsc200a-usb0.conf)
	ip addr replace "$ADDR" dev "$ifname" && ip link set "$ifname" up ||
		die "cannot set $ADDR on $ifname"
	# DHCP for the PC: only on this interface, no DNS, no default route, no NAT
	if command -v dnsmasq >/dev/null; then
		getent passwd dnsmasq >/dev/null && user=dnsmasq || user=nobody
		systemctl is-active -q "$DHCP_UNIT.service" ||
			systemd-run -q --unit="$DHCP_UNIT" --collect -p Restart=on-failure \
				-p Description="DHCP for the USB network link (jmsc200a-usb-mode)" \
				"$(command -v dnsmasq)" --keep-in-foreground --conf-file=/dev/null \
				--user="$user" --port=0 --interface="$ifname" --bind-dynamic --leasefile-ro \
				--dhcp-range=10.55.0.10,10.55.0.30,255.255.255.0,1h \
				--dhcp-option=3 --dhcp-option=6 --dhcp-authoritative ||
			say "warning: DHCP server did not start; set 10.55.0.2/24 on the PC"
		dhcp="PC gets 10.55.0.10-30 by DHCP"
	else
		dhcp="no DHCP (dnsmasq not installed): set 10.55.0.2/24 on the PC"
	fi
	systemctl --no-block start serial-getty@ttyGS0.service 2>/dev/null
	say "USB network on $u: box $ifname = ${ADDR%/*}, $dhcp; serial console on ttyGS0"
}

status() {
	local f u ifname fn
	echo "saved mode:   $(saved)  ($CONF$([[ -e $CONF ]] || echo ', not set: default'))"
	if f=$(role_file); then echo "OTG port now: $(cat "$f")"; else echo "OTG port now: unknown (no role switch)"; fi
	if u=$(udc); then
		fn=$(udc_function "$u")
		echo "device ctrl:  $u, $(cat "/sys/class/udc/$u/state" 2>/dev/null), gadget driver: ${fn:-none}"
		[[ $(cur_role) == host && -n $fn ]] &&
			echo "WARNING:      a gadget is bound while the port is a host; USB devices will fail there. Run: sudo jmsc200a-usb-mode host"
	fi
	if [[ -n $(cat "$G/UDC" 2>/dev/null) ]]; then
		ifname=$(cat "$G/functions/ncm.usb0/ifname" 2>/dev/null)
		echo "gadget:       bound, $ifname $(ip -4 -br addr show dev "$ifname" 2>/dev/null | awk '{print $2, $3}')"
		echo "DHCP:         $(systemctl is-active "$DHCP_UNIT.service" 2>/dev/null)"
	else
		echo "gadget:       not set up"
	fi
	echo "ports:        blue = USB 3, host only; the other port = OTG (host or device)"
}

need_root() { [[ $(id -u) == 0 ]] || die "run as root (sudo jmsc200a-usb-mode $1)"; }
to_host() {
	gadget_down
	release_udc                   # dies (port unchanged) if a gadget cannot be unbound
	set_role host
}
case "${1:-}" in
host)
	need_root host
	to_host
	save host
	;;
device)
	need_root device
	# order: role first (PHY to DWC2), then bind the gadget
	set_role device
	# a subshell, so a failed gadget does not leave the port without a function
	if (gadget_up); then
		save device
	else
		to_host
		die "device mode failed; the OTG port is a host again"
	fi
	;;
apply)
	need_root apply
	m=$(saved)
	if [[ $m == device ]]; then
		set_role device && gadget_up
	else
		# a beta3+ device tree already starts the port as host; this also
		# switches a kernel whose device tree starts it as a device
		if wait_for role_file; then to_host; else say "no USB role switch; nothing to do"; fi
	fi
	;;
status) status ;;
*)
	echo "usage: jmsc200a-usb-mode host|device|status|apply" >&2
	exit 2
	;;
esac
