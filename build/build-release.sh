#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Build the installable release archive jmsc200a-linux-VERSION.zip.
#   build-release.sh VERSION KERNEL_DIR WORK_DIR OUT_DIR
#     KERNEL_DIR: Image.gz, fire.dtb, modules-<release>.tar.gz built from
#                 github.com/themayankraut/linux-amlogic-sc2 (see BUILDING.md)
#     WORK_DIR:   scratch space on a Linux filesystem (needs ~6 GB)
#     OUT_DIR:    where the zip and its .sha256 are written
# Steps: static arm64 tools -> Debian root filesystems -> boot-ml.img (kernel +
# initramfs) -> stage-2 payload -> rescue.img (ext4 for the cache partition)
# -> zip with installer, box scripts, images and SHA256SUMS.
set -euo pipefail
VER=$1; K=$(readlink -f "$2"); W=$3; OUT=$4
SRC=$(cd "$(dirname "$0")/.." && pwd)
log() { echo "[release $(date +%H:%M:%S)] $*"; }
[ "$(id -u)" = 0 ] || { echo "run as root (loop mounts, chroot)"; exit 1; }
case "$VER" in *[!0-9A-Za-z.-]*|'') echo "bad version"; exit 1 ;; esac
for f in Image.gz fire.dtb; do [ -f "$K/$f" ] || { echo "missing $K/$f"; exit 1; }; done
mkdir -p "$W" "$OUT"
W=$(readlink -f "$W"); OUT=$(readlink -f "$OUT")
T=$W/tools
rm -rf "$T"; mkdir -p "$T"

# work on a copy of the repository with Unix line endings (a Windows checkout
# may have CRLF in the scripts that end up on the box)
REPO=$W/src
rm -rf "$REPO"; mkdir -p "$REPO"
( cd "$SRC" && tar --exclude=.git -cf - . ) | tar -C "$REPO" -xf -
find "$REPO" -type f \( -name '*.sh' -o -name '*.service' -o -name '*.timer' -o -name '*.conf' -o -name '*.c' \
	-o -name '*.py' -o -name init -o -name MODES -o -name modules.order \) -exec sed -i 's/\r$//' {} +
# never ship a script with a syntax error (box scripts, installer, initramfs init)
bad=0
for f in "$REPO"/rootfs/*.sh "$REPO"/rootfs/*/*.sh "$REPO"/installer/box/*.sh "$REPO"/installer/install.sh \
	"$REPO"/build/*.sh "$REPO"/tools/initramfs/mainline/init; do
	[ -f "$f" ] || continue
	bash -n "$f" || { echo "SYNTAX ERROR: ${f#"$REPO"/}"; bad=1; }
done
for f in "$REPO"/rootfs/*.py; do
	python3 -c 'import ast, sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1])' "$f" || { echo "SYNTAX ERROR: ${f#"$REPO"/}"; bad=1; }
done
[ $bad = 0 ] || { echo "refusing to build: fix the syntax errors above"; exit 1; }

log "static arm64 tools"
CC=aarch64-linux-gnu-gcc
CF="-O2 -static -s -Wall -Wextra -Werror -std=gnu11"
$CC $CF -o "$T/jmsc200a-env" "$REPO/tools/jmsc200a-env/jmsc200a-env.c"
$CC $CF -o "$T/jmsc200a-fw" "$REPO/tools/jmsc200a-fw.c"
$CC $CF -o "$T/jmsc200a-subvol" "$REPO/tools/jmsc200a-subvol/jmsc200a-subvol.c"
log "tee-supplicant without RPMB emulation (optee_client, pinned source)"
DL_DIR="$W/dl" bash "$REPO/build/build-optee-client.sh" "$T"
# VARIANT=desktop: the same release with LXQt/labwc, media players and Firefox
# in the main system (build-desktop.sh); unset or "server": unchanged image.
# DESKTOP_DEBS may hold prebuilt jmsc200a-ffmpeg-v4l2request/jmsc200a-kodi .debs
# (build-ffmpeg-v4l2request.sh, build-kodi.sh; hours under qemu-user).
VARIANT=${VARIANT:-server}
case "$VARIANT" in server|desktop) ;; *) echo "VARIANT must be server or desktop"; exit 1 ;; esac
DEBS=${UPDATE_DEBS:-${DESKTOP_DEBS:-$W/debs}}
mkdir -p "$DEBS"; DEBS=$(readlink -f "$DEBS")
if [ -z "${UPDATE_DEBS:-}" ]; then
	log "update packages from pinned sources (VA-API driver, GStreamer crop fix)"
	DL_DIR="$W/dl" bash "$REPO/build/build-libva-v4l2-request.sh" "$W/buildroot" "$DEBS"
	DL_DIR="$W/dl" bash "$REPO/build/build-gst-v4l2codecs-fix.sh" "$W/buildroot" "$DEBS"
fi
if [ "$VARIANT" = desktop ] && ! ls "$DEBS"/jmsc200a-lxqt-wayland-session_*.deb >/dev/null 2>&1; then
	DL_DIR="$W/dl" bash "$REPO/build/build-lxqt-wayland-session.sh" "$W/buildroot" "$DEBS"
fi

# ROOTFS_CACHE=DIR (optional): cache the root filesystems after build-rootfs.sh (stage
# "rootfs", shared by both variants) and after build-desktop.sh (stage "desktop"). A cached
# stage is restored, its kernel modules are replaced by KERNEL_DIR's and this repository's
# scripts (and the desktop configuration) are installed again: a new kernel or a script fix
# does not rerun debootstrap/apt. The key covers what decides the packages (build scripts,
# apt pin, file names under rootfs/, the desktop .debs). Delete the cache for a full rebuild
# (Debian package updates, removed files).
CACHE=${ROOTFS_CACHE:-}
if [ -n "$CACHE" ]; then mkdir -p "$CACHE"; CACHE=$(readlink -f "$CACHE"); fi
ckey() {  # stage
	{
		cat "$REPO/build/build-rootfs.sh" "$REPO/rootfs/jmsc200a-mesa-backports.pref"
		(cd "$REPO/rootfs" && find . -type f | LC_ALL=C sort)
		if [ "$1" = desktop ]; then cat "$REPO/build/build-desktop.sh"; (cd "$DEBS" && sha256sum ./*.deb); fi
	} | sha256sum | cut -c1-16
}
swap_modules() {  # replace /lib/modules in both roots by KERNEL_DIR's modules tar
	local r md
	for r in "$W/rootfs/main" "$W/rootfs/rescue"; do
		md=$r/lib/modules; [ -L "$r/lib" ] && md=$r/usr/lib/modules
		rm -rf "$md"; mkdir -p "$md"
		tar -C "$md" -xzf "$(set -- "$K"/modules-*.tar.gz; echo "$1")"
		log "  $(basename "$r"): modules $(ls "$md" | paste -sd' ')"
	done
}
restore_stage() {  # stage: 0 = restored from the cache
	local f
	[ -n "$CACHE" ] || return 1
	f=$CACHE/$1-$(ckey "$1").tar
	[ -s "$f" ] || return 1
	log "root filesystems: cached stage '$1' (${f##*/}): new kernel modules + our scripts"
	rm -rf "$W/rootfs"; mkdir -p "$W/rootfs"
	tar -C "$W/rootfs" --numeric-owner --xattrs --xattrs-include='*' --acls -xpf "$f"
	swap_modules
	bash "$REPO/build/refresh-scripts.sh" "$REPO" "$T" "$W/rootfs"
}
save_stage() {  # stage
	local f
	[ -n "$CACHE" ] || return 0
	f=$CACHE/$1-$(ckey "$1").tar
	tar -C "$W/rootfs" --numeric-owner --xattrs --xattrs-include='*' --acls -cf "$f.tmp" . && mv "$f.tmp" "$f"
	log "cached stage '$1' as ${f##*/} ($(du -h "$f" | cut -f1))"
}
DESKTOP_DONE=0
if [ "${REUSE_ROOTFS:-0}" = 1 ] && [ -d "$W/rootfs/main/usr" ] && [ -d "$W/rootfs/rescue/usr" ]; then
	log "root filesystems: reusing $W/rootfs (REUSE_ROOTFS=1); refreshing our scripts"
	bash "$REPO/build/refresh-scripts.sh" "$REPO" "$T" "$W/rootfs"
elif [ "$VARIANT" = desktop ] && restore_stage desktop; then
	log "desktop variant: packages from the cache, configuration again"
	DESKTOP_CONFIG_ONLY=1 bash "$REPO/build/build-desktop.sh" "$REPO" "$W/rootfs" "$DEBS"
	DESKTOP_DONE=1
elif restore_stage rootfs; then
	:
else
	log "root filesystems"
	bash "$REPO/build/build-rootfs.sh" "$REPO" "$K" "$T" "$W/rootfs"
	save_stage rootfs
fi
if [ "$VARIANT" = desktop ] && [ $DESKTOP_DONE = 0 ]; then
	log "desktop variant of the main system"
	bash "$REPO/build/build-desktop.sh" "$REPO" "$W/rootfs" "$DEBS"
	save_stage desktop
fi

for root in "$W/rootfs/main" "$W/rootfs/rescue"; do
	[ ! -s "$root/etc/machine-id" ] || { echo "machine-id in $root"; exit 1; }
	# Nothing of the build machine's network setup in the images (also for root filesystems
	# from ROOTFS_CACHE or REUSE_ROOTFS): debootstrap copies the host's /etc/resolv.conf and
	# systemd-resolved's postinst keeps it as /etc/.resolv.conf.systemd-resolved.bak. The
	# image's /etc/resolv.conf is the link to systemd-resolved's stub (NetworkManager on the
	# main system and systemd-networkd on the rescue system both feed systemd-resolved).
	for f in "$root"/etc/.resolv.conf* "$root"/etc/resolv.conf?*; do
		if [ -e "$f" ] || [ -L "$f" ]; then rm -f "$f"; log "  removed ${f#"$W"/rootfs/} (build machine copy)"; fi
	done
	[ "$(readlink "$root/etc/resolv.conf")" = ../run/systemd/resolve/stub-resolv.conf ] ||
		{ echo "$root/etc/resolv.conf is not the link to systemd-resolved's stub"; exit 1; }
	traces=$(cd "$root" && {
		grep -rIlE --exclude-dir=dpkg 'ts\.net|10\.255\.255\.254|Set by the assistant|generated by WSL|/mnt/c/' \
			etc root var/lib usr/local/etc home
		grep -rIl 'nameserver' etc
	} 2>/dev/null || true)
	[ -z "$traces" ] || { echo "build machine traces (DNS setup, host paths) in $root:"; echo "$traces"; exit 1; }
	# no keys and none of the firmware each box brings itself: the RTL8822ES Wi-Fi/Bluetooth files
	# (stage 1 takes them from the box's Android), the video decoder microcode and its TA
	if find "$root" \( -name authorized_keys -o -name 'ssh_host_*_key' -o -name 'id_ed25519' \
		-o -name 'rtw8822e_*' -o -name 'rtl8822es_*' \
		-o -name 'video_ucode.bin' -o -name '526fc4fc-*.ta' \) -print -quit | grep -q .; then
		echo "unexpected keys or device firmware in $root"; exit 1
	fi
	# other RTL8822 firmware only from a Debian package (firmware-realtek: RTL8822CS, ...); a file
	# no package owns was copied in by hand (paths compared with /usr/lib and /lib merged)
	unowned=$(comm -23 \
		<(cd "$root" && find . \( -name 'rtl8822*' -o -name 'rtw8822*bin' \) | sed 's#^\.##; s#^/usr/lib/#/lib/#' | LC_ALL=C sort -u) \
		<(cat "$root"/var/lib/dpkg/info/*.list | sed 's#^/usr/lib/#/lib/#' | LC_ALL=C sort -u))
	[ -z "$unowned" ] || { echo "RTL8822 firmware in $root that no Debian package owns:"; echo "$unowned"; exit 1; }
done
log "boot-ml.img (mainline kernel + initramfs)"
# initramfs = init + MODES + modules.order from this repository, the btrfs
# module stack from the kernel's modules tar, BusyBox from Debian, and
# jmsc200a-subvol built above
IR=$W/initramfs
rm -rf "$IR" "$W/kmod" "$W/bbox"; mkdir -p "$IR/bin" "$IR/lib/modules" "$W/kmod" "$W/bbox"
install -m 755 "$REPO/tools/initramfs/mainline/init" "$IR/init"
cp "$REPO/tools/initramfs/mainline/MODES" "$IR/MODES"
cp "$REPO/tools/initramfs/mainline/modules.order" "$IR/lib/modules/modules.order"
tar -C "$W/kmod" -xzf "$(ls "$K"/modules-*.tar.gz | head -n 1)"
for m in $(cat "$IR/lib/modules/modules.order"); do
	f=$(find "$W/kmod" -name "$m" | head -n 1)
	[ -n "$f" ] || { echo "module $m not in the kernel's modules tar"; exit 1; }
	install -m 644 "$f" "$IR/lib/modules/$m"
done
dpkg-deb -x "$(ls "$W"/rootfs/busybox-static_*.deb | head -n 1)" "$W/bbox"
BB=""
for c in "$W/bbox/usr/bin/busybox" "$W/bbox/bin/busybox"; do [ -f "$c" ] && [ ! -L "$c" ] && BB=$c && break; done
[ -n "$BB" ] || { echo "no busybox binary in the busybox-static package"; exit 1; }
install -m 755 "$BB" "$IR/bin/busybox"
install -m 755 "$T/jmsc200a-subvol" "$IR/bin/jmsc200a-subvol"
# the initramfs is useless without these: check before building the image
for b in "$IR/bin/busybox" "$IR/bin/jmsc200a-subvol"; do
	file -b "$b" | grep -q 'ELF 64-bit LSB executable, ARM aarch64.*statically linked' ||
		{ echo "$b is not a static arm64 executable: $(file -b "$b")"; exit 1; }
done
head -n 1 "$IR/init" | grep -q '^#!/bin/busybox sh' || { echo "init has no busybox shebang"; exit 1; }
bash "$REPO/build/test-provision.sh" "$IR/init" "$IR/bin/busybox" "$W/rootfs/main"
python3 "$REPO/build/mkbootv2.py" cpio "$IR" "$W/initramfs.cpio.gz" >/dev/null
python3 "$REPO/build/mkbootv2.py" image "$K/Image.gz" "$W/initramfs.cpio.gz" "$W/boot-ml.img"
SZ=$(stat -c %s "$W/boot-ml.img")
[ "$SZ" -le $((24 * 1024 * 1024)) ] || { echo "boot-ml.img larger than 24 MiB"; exit 1; }

log "stage-2 payload"
P=$W/payload
rm -rf "$P"; mkdir -p "$P"
tar -C "$W/rootfs/main" --numeric-owner -czf "$P/main-rootfs.tar.gz" .
cp "$W/boot-ml.img" "$K/fire.dtb" "$P/"
cp "$K"/modules-*.tar.gz "$P/"
ls -l "$P"

log "rescue.img (ext4 for cache: rescue system in /debian + payload)"
IMG=$W/rescue.img
rm -f "$IMG"
need=$(( $(du -sm "$W/rootfs/rescue" | cut -f1) + $(du -sm "$P" | cut -f1) + 160 ))
[ $need -lt 1500 ] || { echo "rescue system + payload ($need MiB) do not fit the 1536 MiB cache"; exit 1; }
fallocate -l 1450m "$IMG"
mkfs.ext4 -F -q -L rescue -O ^orphan_file,^metadata_csum_seed "$IMG"
MNT=$W/rmnt; mkdir -p "$MNT"
mount -o loop "$IMG" "$MNT"
trap 'umount "$MNT" 2>/dev/null || true' EXIT
mkdir -p "$MNT/debian"
rsync -aHAX --numeric-ids "$W/rootfs/rescue/" "$MNT/debian/"
mkdir -p "$MNT/debian/var/lib/jmsc200a/payload"
rsync -a --numeric-ids "$P/" "$MNT/debian/var/lib/jmsc200a/payload/"
[ -s "$MNT/debian/var/lib/jmsc200a/payload/main-rootfs.tar.gz" ] ||
	{ echo "missing Debian installation payload"; exit 1; }
[ -x "$MNT/debian/sbin/init" ] || { echo "rescue root has no /sbin/init"; exit 1; }
[ ! -e "$MNT/debian/root/.ssh/authorized_keys" ] || { echo "key in rescue root"; exit 1; }
for f in "$MNT/debian/var/lib/jmsc200a/payload/"*; do
	case "${f##*/}" in *rtw*|*rtl*) echo "firmware in payload"; exit 1 ;; esac
done
df -m "$MNT" | tail -1
sync; umount "$MNT"; trap - EXIT
e2fsck -fn "$IMG" >/dev/null

log "release tree"
NAME=jmsc200a-linux-$VER
[ "$VARIANT" = server ] || NAME=jmsc200a-linux-desktop-$VER
S=$W/$NAME
rm -rf "$S"; mkdir -p "$S/box" "$S/images"
cp "$W/boot-ml.img" "$K/fire.dtb" "$IMG" "$S/images/"
install -m 755 "$T/jmsc200a-env" "$T/jmsc200a-fw" "$S/box/"
for f in check backup stage1 slot rescue-retry-first-start; do install -m 755 "$REPO/installer/box/$f.sh" "$S/box/$f.sh"; done
install -m 755 "$REPO/rootfs/jmsc200a-restore-stock.sh" "$S/box/restore-stock.sh"
cp "$REPO/installer/install.ps1" "$REPO/installer/install.bat" "$REPO/installer/install.sh" "$S/"
chmod 755 "$S/install.sh"
cp "$REPO/LICENSE" "$S/LICENSE.txt"
mkdir -p "$S/docs"
cp "$REPO"/docs/{INSTALL,RECOVERY,UPDATES,FIRMWARE,DESIGN,BUILDING,USB,DESKTOP}.md "$S/docs/"
sed 's|(LICENSE)|(LICENSE.txt)|g' "$REPO/README.md" > "$S/README.md"
cp "$REPO/CHANGELOG.md" "$S/"
sed "s/@VERSION@/$VER/g" "$REPO/installer/README.txt" > "$S/README.txt"
echo "$VER" > "$S/VERSION"
# text files the PC side reads: CRLF for Windows only where it matters
for f in install.bat README.txt LICENSE.txt; do sed -i 's/\r$//; s/$/\r/' "$S/$f"; done
for f in "$S"/box/*.sh "$S/install.sh" "$S/install.ps1"; do sed -i 's/\r$//' "$f"; done
# what stage 1 checks on the box (flat layout in /data/local/tmp/jmsc200a)
( cd "$S" && sha256sum box/jmsc200a-env box/jmsc200a-fw box/stage1.sh box/slot.sh images/boot-ml.img \
	images/fire.dtb images/rescue.img | sed 's#  [a-z]*/#  #' > box/STAGE1.SHA256SUMS )
( cd "$S" && find . -type f ! -name SHA256SUMS -printf '%P\n' | sort | xargs sha256sum > SHA256SUMS )

log "zip"
rm -f "$OUT/$NAME.zip"
( cd "$W" && zip -q -r -9 "$OUT/$NAME.zip" "$NAME" )
( cd "$OUT" && sha256sum "$NAME.zip" > "$NAME.zip.sha256" )
ls -l "$OUT/$NAME.zip"; cat "$OUT/$NAME.zip.sha256"

log "kernel update bundle for installed systems"
TOOLS_DIR="$T" UPDATE_DEBS="$DEBS" bash "$REPO/build/build-update.sh" "$VER" "$K" "$W/boot-ml.img" "$OUT"
log DONE
