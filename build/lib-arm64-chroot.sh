# SPDX-License-Identifier: GPL-2.0-only
# Sourced by the media build scripts (build-libva-v4l2-request.sh,
# build-ffmpeg-v4l2request.sh, build-kodi.sh): a Debian 13 (trixie) arm64
# build root that matches the box's libraries exactly, run through qemu-user
# (build/qemu-binfmt.sh). Created once with debootstrap and reused.
#
#   ac_ensure DIR PKG...   create DIR if needed, install the packages
#   ac_run DIR CMD...      run CMD in DIR (as root, /proc /sys /dev mounted)
#
# SNAPSHOT=YYYYMMDDTHHMMSSZ (optional) takes all packages from
# snapshot.debian.org at that time, for byte-identical rebuilds.
# trixie-backports is enabled for linux-libc-dev (kernel 7.3 uAPI headers:
# every stateless decoder control the box's kernel offers).
AC_SUITE=trixie
if [ -n "${SNAPSHOT:-}" ]; then
	AC_MIRROR=http://snapshot.debian.org/archive/debian/$SNAPSHOT
	AC_SEC=http://snapshot.debian.org/archive/debian-security/$SNAPSHOT
else
	AC_MIRROR=http://deb.debian.org/debian
	AC_SEC=http://security.debian.org/debian-security
fi
AC_LIB_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

ac_mount() {
	mountpoint -q "$1/proc" || mount -t proc proc "$1/proc"
	mountpoint -q "$1/sys" || mount -t sysfs sys "$1/sys"
	mountpoint -q "$1/dev" || mount --bind /dev "$1/dev"
	mountpoint -q "$1/dev/pts" || mount --bind /dev/pts "$1/dev/pts"
}
ac_umount() {
	local m
	for m in dev/pts dev sys proc; do umount -l "$1/$m" 2>/dev/null || true; done
}
ac_run() {
	local d=$1; shift
	ac_mount "$d"
	chroot "$d" /usr/bin/env -i HOME=/root PATH=/usr/sbin:/usr/bin:/sbin:/bin LANG=C.UTF-8 \
		DEBIAN_FRONTEND=noninteractive SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-}" "$@"
}
ac_ensure() {
	local d=$1; shift
	[ "$(id -u)" = 0 ] || { echo "run as root (debootstrap, chroot)"; return 1; }
	bash "$AC_LIB_DIR/qemu-binfmt.sh"
	# the marker is written only after a complete debootstrap: never reuse a half-built root
	if [ ! -f "$d/.jmsc200a-build-root" ]; then
		ac_umount "$d"
		echo "[chroot] debootstrap $AC_SUITE arm64 -> $d"
		rm -rf "$d"
		debootstrap --arch=arm64 --variant=buildd "$AC_SUITE" "$d" "$AC_MIRROR"
		cat > "$d/etc/apt/sources.list" <<-EOF
		deb $AC_MIRROR $AC_SUITE main
		deb $AC_MIRROR $AC_SUITE-updates main
		deb $AC_SEC $AC_SUITE-security main
		deb $AC_MIRROR $AC_SUITE-backports main
		EOF
		[ -z "${SNAPSHOT:-}" ] ||
			echo 'Acquire::Check-Valid-Until "false";' > "$d/etc/apt/apt.conf.d/90snapshot"
		printf 'APT::Install-Recommends "false";\n' > "$d/etc/apt/apt.conf.d/90norecommends"
		printf '#!/bin/sh\nexit 101\n' > "$d/usr/sbin/policy-rc.d"; chmod 755 "$d/usr/sbin/policy-rc.d"
		ac_run "$d" apt-get update -q
		date -u > "$d/.jmsc200a-build-root"
	fi
	[ $# = 0 ] && return 0
	# finish an install that was interrupted earlier (killed build, restarted host)
	ac_run "$d" dpkg --configure -a >/dev/null 2>&1 || true
	ac_run "$d" apt-get install -y -q -f >/dev/null 2>&1 || true
	# kernel uAPI headers of the box's kernel series
	ac_run "$d" apt-get install -y -q -t "$AC_SUITE-backports" linux-libc-dev >/dev/null
	ac_run "$d" apt-get install -y -q "$@" >/dev/null
}
# Build a .deb from a staged tree: ac_deb ROOT OUT_DIR (ROOT/DEBIAN/control written by the caller)
ac_deb() {
	find "$1" -exec touch -h -d "@${SOURCE_DATE_EPOCH:-0}" {} +
	dpkg-deb --root-owner-group -Zxz --build "$1" "$2" >/dev/null
}
