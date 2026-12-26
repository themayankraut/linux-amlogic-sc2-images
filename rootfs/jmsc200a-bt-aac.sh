#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Opt-in: AAC for Bluetooth headphones (desktop image). Never installed by
# default. Debian's PipeWire has no AAC because the AAC encoder library,
# Fraunhofer's FDK AAC (libfdk-aac), is in Debian's non-free archive.
#
#   jmsc200a-bt-aac install PLUGIN.deb [--yes]
#       PLUGIN.deb = jmsc200a-pipewire-bt-aac_<version>_arm64.deb (e.g. 1.4.2-1jmsc2)
#       from the JMSC200A release (check it against the release SHA256SUMS)
#   jmsc200a-bt-aac remove
#   jmsc200a-bt-aac status
#
# "install" adds Debian's non-free archive for the package libfdk-aac2t64
# only (an apt pin blocks every other non-free package), shows the FDK AAC
# license from that package and installs it plus the plugin after the user
# accepts. The plugin is PipeWire's own AAC codec module (MIT license, no FDK
# code), built from Debian's PipeWire source by build/build-pipewire-bt-aac.sh.
set -eu
PATH=/usr/local/sbin:/usr/sbin:/sbin:/usr/local/bin:/usr/bin:/bin
LIST=/etc/apt/sources.list.d/jmsc200a-fdk-aac.list
PIN=/etc/apt/preferences.d/jmsc200a-fdk-aac
PKG=jmsc200a-pipewire-bt-aac
LIB=libfdk-aac2t64
die() { echo "jmsc200a-bt-aac: $*" >&2; exit 1; }
YES=0
for a in "$@"; do [ "$a" = --yes ] && YES=1; done

case "${1:-}" in
install)
	[ "$(id -u)" = 0 ] || die "run as root: sudo jmsc200a-bt-aac install PLUGIN.deb"
	deb=${2:-}
	[ -f "$deb" ] || die "usage: jmsc200a-bt-aac install jmsc200a-pipewire-bt-aac_*_arm64.deb"
	deb=$(readlink -f "$deb")
	[ "$(dpkg-deb -f "$deb" Package 2>/dev/null)" = "$PKG" ] || die "$deb is not the $PKG package"
	dep=$(dpkg-deb -f "$deb" Depends)
	# new plugins: ">= X" and "<< Y" (any Debian revision of one PipeWire release);
	# older ones: "= X"
	lo=$(echo "$dep" | sed -n 's/.*libspa-0.2-bluetooth (>= \([^)]*\)).*/\1/p')
	hi=$(echo "$dep" | sed -n 's/.*libspa-0.2-bluetooth (<< \([^)]*\)).*/\1/p')
	eq=$(echo "$dep" | sed -n 's/.*libspa-0.2-bluetooth (= \([^)]*\)).*/\1/p')
	have=$(dpkg-query -W -f '${Version}' libspa-0.2-bluetooth 2>/dev/null) ||
		die "PipeWire Bluetooth support (libspa-0.2-bluetooth) is not installed"
	if [ -n "$eq" ]; then
		[ "$eq" = "$have" ] || die "plugin is for PipeWire $eq, this system has $have: use the matching plugin"
	elif [ -n "$lo" ] && [ -n "$hi" ]; then
		dpkg --compare-versions "$have" ge "$lo" && dpkg --compare-versions "$have" lt "$hi" ||
			die "plugin is for PipeWire $lo up to (not incl.) $hi, this system has $have: use the matching plugin"
	else
		die "$deb does not say which PipeWire it is for"
	fi
	# Debian non-free, restricted to the FDK AAC library
	. /etc/os-release
	echo "deb http://deb.debian.org/debian $VERSION_CODENAME non-free
deb http://deb.debian.org/debian $VERSION_CODENAME-updates non-free
deb http://security.debian.org/debian-security $VERSION_CODENAME-security non-free" > "$LIST"
	cat > "$PIN" <<-EOF
	# jmsc200a-bt-aac: from Debian non-free only the FDK AAC library
	Package: *
	Pin: release c=non-free
	Pin-Priority: -1

	Package: $LIB
	Pin: release c=non-free
	Pin-Priority: 500
	EOF
	apt-get update -q >/dev/null
	t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
	( cd "$t" && apt-get download -q "$LIB" >/dev/null ) || die "cannot download $LIB from Debian non-free"
	dpkg-deb --fsys-tarfile "$t"/${LIB}_*.deb | tar -C "$t" -xf - ./usr/share/doc/$LIB/copyright 2>/dev/null || :
	cat <<-EOF
	AAC for Bluetooth needs two packages:

	1. $LIB (Debian, non-free): the Fraunhofer FDK AAC Codec Library. It is
	   proprietary-licensed ("Software License for The Fraunhofer FDK AAC Codec
	   Library for Android", below). That license grants no patent rights;
	   AAC may be covered by patents where you live. You are responsible for
	   your use of it.
	2. $PKG (JMSC200A): PipeWire's AAC codec module, MIT license (PipeWire),
	   contains no FDK AAC code; it uses library 1 at run time.

	The license of $LIB follows.
	======================================================================
	EOF
	cat "$t/usr/share/doc/$LIB/copyright" 2>/dev/null || echo "(license file not found in the package)"
	echo "======================================================================"
	if [ $YES = 0 ]; then
		printf 'Type "yes" to accept and install: '
		read -r ans
		[ "$ans" = yes ] || { rm -f "$LIST" "$PIN"; apt-get update -q >/dev/null; die "cancelled"; }
	fi
	apt-get install -y "$t"/${LIB}_*.deb "$deb"
	echo "AAC installed. Restart your audio (or log out and in): systemctl --user restart wireplumber pipewire"
	echo "Pair or reconnect the headphones; the codec shows in: wpctl inspect @DEFAULT_AUDIO_SINK@ | grep codec"
	;;
remove)
	[ "$(id -u)" = 0 ] || die "run as root: sudo jmsc200a-bt-aac remove"
	apt-get purge -y "$PKG" "$LIB" 2>/dev/null || :
	rm -f "$LIST" "$PIN"
	apt-get update -q >/dev/null || :
	echo "AAC removed (plugin, FDK AAC library and the non-free source entry)."
	;;
status)
	dpkg-query -W -f '${Package} ${Version} ${Status}\n' "$PKG" "$LIB" 2>/dev/null || echo "AAC: not installed"
	;;
*)
	sed -n '3,18p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
