#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Build the two Debian 13 (trixie) arm64 root filesystems of a release:
#   OUT/main     the system installed on userdata (btrfs @)
#   OUT/rescue   the rescue system on the cache partition
# Runs as root on an x86-64 Debian/Ubuntu host with debootstrap and
# qemu-user-static (binfmt_misc entry for aarch64 with the F flag, see
# BUILDING.md). Packages are installed with apt inside the chroot, so they are
# registered in dpkg and update normally on the box.
#
#   build-rootfs.sh REPO_DIR KERNEL_DIR TOOLS_DIR OUT_DIR
#     KERNEL_DIR holds modules-<release>.tar.gz
# Also leaves OUT_DIR/busybox-static_*.deb (Debian's arm64 static BusyBox) for
# the initramfs.
#     TOOLS_DIR holds the static arm64 jmsc200a-env (build-release.sh builds it)
set -euo pipefail
REPO=$(readlink -f "$1"); K=$(readlink -f "$2"); T=$(readlink -f "$3"); OUT=$4
SUITE=trixie
MIRROR=http://deb.debian.org/debian
log() { echo "[rootfs $(date +%H:%M:%S)] $*"; }

[ "$(id -u)" = 0 ] || { echo "run as root"; exit 1; }
bash "$REPO/build/qemu-binfmt.sh"
ls "$K"/modules-*.tar.gz >/dev/null || { echo "no modules tar in $K"; exit 1; }

COMMON="systemd systemd-sysv systemd-resolved systemd-timesyncd udev dbus kmod
 iproute2 iputils-ping ethtool openssh-server sudo btrfs-progs e2fsprogs dosfstools
 openssl ca-certificates curl wget nano less procps psmisc htop bash-completion
 avahi-daemon libnss-mdns zstd xz-utils gzip fdisk usbutils
 wpasupplicant iw wireless-regdb rfkill bluez apt-utils"
MAINONLY="network-manager alsa-utils"
# video decoder (jmsc200a-vendorfw needs python3 + dmsetup; Debian's
# tee-supplicant.service runs our RPMB_EMU=OFF build) and the pinhole daemon
MAINONLY="$MAINONLY python3 dmsetup tee-supplicant"
# Wi-Fi and Bluetooth firmware of the RTL8822CS (SDIO 024c:c822) fitted to some boxes:
# rtw88/rtw8822c_fw.bin, rtl_bt/rtl8822cs_fw.bin + _config.bin (non-free-firmware, see
# sources.list below). The RTL8822ES firmware is not in it; stage 1 takes that from the box.
MAINONLY="$MAINONLY firmware-realtek"

mounts_off() {
	for d in "$@"; do
		for m in dev/pts dev proc sys; do umount -l "$d/$m" 2>/dev/null || true; done
	done
}
chroot_on() { # DIR
	mount --bind /dev "$1/dev"; mount --bind /dev/pts "$1/dev/pts"
	mount -t proc proc "$1/proc"; mount -t sysfs sys "$1/sys"
}

rm -rf "$OUT"; mkdir -p "$OUT"
B=$OUT/base
trap 'mounts_off "$B" "$OUT/main" "$OUT/rescue"' EXIT

log "debootstrap $SUITE arm64 (minbase)"
debootstrap --arch=arm64 --variant=minbase --include=ca-certificates "$SUITE" "$B" "$MIRROR"

cat > "$B/etc/apt/sources.list" <<EOF
deb $MIRROR $SUITE main non-free-firmware
deb $MIRROR $SUITE-updates main non-free-firmware
deb http://security.debian.org/debian-security $SUITE-security main non-free-firmware
deb $MIRROR $SUITE-backports main
EOF
# kernels come only from this project (the inactive boot partition); Debian kernels cannot boot here
mkdir -p "$B/etc/apt/preferences.d"
cat > "$B/etc/apt/preferences.d/jmsc200a-no-debian-kernel" <<'EOF'
Package: linux-image-* linux-headers-* grub-* u-boot*
Pin: release *
Pin-Priority: -1
EOF
sed 's/\r$//' "$REPO/rootfs/jmsc200a-mesa-backports.pref" > "$B/etc/apt/preferences.d/jmsc200a-mesa-backports"
printf 'APT::Install-Recommends "false";\n' > "$B/etc/apt/apt.conf.d/90jmsc200a-no-recommends"
# no policy-rc.d: services must not start inside the chroot
printf '#!/bin/sh\nexit 101\n' > "$B/usr/sbin/policy-rc.d"; chmod 755 "$B/usr/sbin/policy-rc.d"

log "packages (common)"
chroot_on "$B"
chroot "$B" /usr/bin/env DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 apt-get update -q
chroot "$B" /usr/bin/env DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 apt-get install -y -q $COMMON
# BusyBox for the initramfs: Debian's static build of the same release
rm -f "$B"/tmp/busybox-static_*.deb
chroot "$B" /bin/sh -c 'cd /tmp && apt-get download -q busybox-static'
mv "$B"/tmp/busybox-static_*.deb "$OUT/"
mounts_off "$B"

# ---------- common configuration ----------
log "common configuration"
: > "$B/etc/machine-id"
rm -f "$B/var/lib/dbus/machine-id"
rm -f "$B"/etc/ssh/ssh_host_*		# every box gets its own host keys on first boot
mkdir -p "$B/etc/systemd/system/ssh.service.d"
cat > "$B/etc/systemd/system/jmsc200a-ssh-keys.service" <<'EOF'
[Unit]
Description=jmsc200a: create this box's own SSH host keys
Before=ssh.service
ConditionPathExists=!/etc/ssh/ssh_host_ed25519_key

[Service]
Type=oneshot
ExecStart=/usr/bin/ssh-keygen -A

[Install]
WantedBy=multi-user.target
EOF
printf '[Unit]\nWants=jmsc200a-ssh-keys.service\nAfter=jmsc200a-ssh-keys.service\n' \
	> "$B/etc/systemd/system/ssh.service.d/10-jmsc200a-keys.conf"
ln -sf /etc/systemd/system/jmsc200a-ssh-keys.service \
	"$B/etc/systemd/system/multi-user.target.wants/jmsc200a-ssh-keys.service"

mkdir -p "$B/etc/systemd/system.conf.d" "$B/etc/systemd/system/multi-user.target.wants"
printf '[Manager]\nRuntimeWatchdogSec=30s\n' > "$B/etc/systemd/system.conf.d/watchdog.conf"
ln -sf /usr/share/zoneinfo/Etc/UTC "$B/etc/localtime"; echo Etc/UTC > "$B/etc/timezone"
log "kernel modules"
mkdir -p "$B/lib/modules"
for t in "$K"/modules-*.tar.gz; do tar -C "$B/lib/modules" -xzf "$t"; done
ls "$B/lib/modules"

# ---------- rescue and main ----------
log "copying base -> rescue, main"
cp -a "$B" "$OUT/rescue"
mv "$B" "$OUT/main"
RS=$OUT/rescue
M=$OUT/main

# rescue: ext4 root on cache (in /debian), networkd + DHCP, persistent journal
echo jmsc200a-rescue > "$RS/etc/hostname"
printf '127.0.0.1 localhost\n127.0.1.1 jmsc200a-rescue\n' > "$RS/etc/hosts"
cat > "$RS/etc/fstab" <<'EOF'
# Rescue system: root is the filesystem labelled "rescue" on the cache partition.
LABEL=rescue / ext4 rw,discard,errors=remount-ro 0 1
EOF
mkdir -p "$RS/etc/systemd/network" "$RS/var/log/journal" "$RS/etc/systemd/journald.conf.d"
printf '[Journal]\nStorage=persistent\nSystemMaxUse=32M\n' > "$RS/etc/systemd/journald.conf.d/99-jmsc200a.conf"
cat > "$RS/etc/systemd/network/10-wired.network" <<'EOF'
[Match]
Name=eth0 end0 en*

[Network]
DHCP=yes
LinkLocalAddressing=ipv4
EOF
for u in systemd-networkd.service systemd-resolved.service avahi-daemon.service ssh.service; do
	chroot "$RS" /bin/systemctl enable "$u" >/dev/null 2>&1 || true
done
# rescue login: root, with the password chosen at installation (set by stage 2)
mkdir -p "$RS/etc/ssh/sshd_config.d"
printf 'PermitRootLogin prohibit-password\nPasswordAuthentication no\n' > "$RS/etc/ssh/sshd_config.d/50-jmsc200a.conf"

# main: btrfs root, NetworkManager (nmtui for Wi-Fi), snapshots
echo jmsc200a > "$M/etc/hostname"
printf '127.0.0.1 localhost\n127.0.1.1 jmsc200a\n' > "$M/etc/hosts"
cat > "$M/etc/fstab" <<'EOF'
# root is mounted by the initramfs (btrfs subvolume @ on /dev/userdata)
/dev/userdata /home        btrfs subvol=@home,noatime 0 0
/dev/userdata /.snapshots  btrfs subvol=@snapshots,noatime 0 0
EOF
mkdir -p "$M/.snapshots"
log "packages (main only)"
chroot_on "$M"
chroot "$M" /usr/bin/env DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 apt-get install -y -q $MAINONLY
mounts_off "$M"
for u in NetworkManager.service systemd-resolved.service avahi-daemon.service ssh.service; do
	chroot "$M" /bin/systemctl enable "$u" >/dev/null 2>&1 || true
done
mkdir -p "$M/etc/ssh/sshd_config.d"
printf 'PermitRootLogin no\nPasswordAuthentication yes\nKbdInteractiveAuthentication no\n' \
	> "$M/etc/ssh/sshd_config.d/50-jmsc200a.conf"
bash "$REPO/build/refresh-scripts.sh" "$REPO" "$T" "$OUT"

# ---------- clean up both ----------
for D in "$RS" "$M"; do
	rm -f "$D/usr/sbin/policy-rc.d" "$D"/etc/ssh/ssh_host_*
	: > "$D/etc/machine-id"
	rm -rf "$D"/var/lib/apt/lists/* "$D"/var/cache/apt/*.bin "$D"/var/cache/apt/archives/*.deb
	rm -rf "$D"/tmp/* "$D"/var/tmp/* "$D"/root/.bash_history
	# debootstrap copies the build machine's /etc/resolv.conf into the new system and
	# systemd-resolved's postinst keeps that copy as /etc/.resolv.conf.systemd-resolved.bak
	# when it links /etc/resolv.conf to its stub: drop the copy (build-release.sh checks)
	rm -f "$D"/etc/.resolv.conf.systemd-resolved.bak
	find "$D/var/log" -type f -delete
	# no root password, no keys: the user account is created at installation
	[ ! -s "$D/root/.ssh/authorized_keys" ] || { echo "authorized_keys in $D"; exit 1; }
done
grep -rl '192\.168\.10\.' "$RS/etc" "$M/etc" && { echo "test address left in /etc"; exit 1; }
log "sizes: $(du -sh "$RS" | cut -f1) rescue, $(du -sh "$M" | cut -f1) main"
log DONE
