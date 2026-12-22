#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Install a kernel update bundle on an installed JMSC200A Debian system.
#   jmsc200a-update [BUNDLE_DIR]      (default: the directory of this script)
# BUNDLE_DIR is an extracted jmsc200a-linux-update-VERSION.tar.gz with:
#   boot-ml.img, modules-RELEASE.tar.gz, RELEASE, VERSION, SHA256SUMS
#
# The new modules are installed next to the running kernel's modules, then
# the boot image is handed to "jmsc200a-kernel install" as a trial kernel.
# The previous kernel stays the good kernel until the new one has booted
# completely; if it does not, the rescue system restores the old one, whose
# modules are still installed. The fallback kernel and the rescue system are
# not changed.
set -eu
PATH=/usr/local/sbin:/usr/sbin:/sbin:/usr/local/bin:/usr/bin:/bin
die() { echo "ERROR: $*" >&2; exit 1; }

B=$(cd "${1:-$(dirname "$0")}" && pwd) || die "no such directory: ${1:-}"
[ "$(id -u)" = 0 ] || die "run as root: sudo $0 $*"
[ "$(stat -f -c %T / 2>/dev/null)" = btrfs ] ||
	die "run this on the installed Debian system, not on the rescue system"
[ -x /usr/local/sbin/jmsc200a-kernel ] && [ -b /dev/jmsc200a-boot ] ||
	die "this system was not installed with the JMSC200A installer"
[ -f /run/jmsc200a-boot-ok ] ||
	die "this boot is not confirmed yet; wait two minutes after start-up, then retry"

cd "$B"
for f in boot-ml.img RELEASE VERSION SHA256SUMS; do [ -f "$f" ] || die "bundle incomplete: $f missing"; done
sha256sum -c --quiet SHA256SUMS || die "bundle files are damaged; download the bundle again"
REL=$(cat RELEASE)
VER=$(cat VERSION)
case "$REL" in ''|*/*|.*|*[!A-Za-z0-9._+-]*) die "invalid release name in RELEASE" ;; esac
MT=modules-$REL.tar.gz
[ -f "$MT" ] || die "bundle incomplete: $MT missing"

# The kernel inside boot-ml.img must be the one the modules were built for.
head -c 8 boot-ml.img | grep -q 'ANDROID!' || die "boot-ml.img is not an Android boot image"
ksz=$(od -An -tu4 -j8 -N4 boot-ml.img | tr -d ' ')
pg=$(od -An -tu4 -j36 -N4 boot-ml.img | tr -d ' ')
[ "$pg" -ge 2048 ] && [ "$ksz" -gt 0 ] || die "unexpected boot image header"
krel=$(dd if=boot-ml.img bs="$pg" skip=1 count=$(( (ksz + pg - 1) / pg )) 2>/dev/null |
	head -c "$ksz" | gzip -dc 2>/dev/null | grep -a -m 1 -o 'Linux version [^ ]*' | cut -d' ' -f3) || :
[ "$krel" = "$REL" ] || die "kernel in boot-ml.img (${krel:-unknown}) does not match the modules ($REL)"
bad=$(tar -tzf "$MT" | grep -v -e "^$REL/" -e "^$REL\$" | head -n 1) || :
[ -z "$bad" ] || die "unexpected path in $MT: $bad"

RUN=$(uname -r)
[ "$REL" != "$RUN" ] || die "kernel $REL is already running; nothing to update"
echo "JMSC200A update $VER: kernel $RUN -> $REL"

# Refuse early instead of installing modules that would only be removed again.
/usr/local/sbin/jmsc200a-kernel status | grep -q '^trial kernel: none' ||
	die "a trial kernel is already pending; restart first (see: sudo jmsc200a-kernel status)"

/usr/local/sbin/jmsc200a-snapshot before-update >/dev/null 2>&1 &&
	echo "snapshot taken (before-update)" || echo "note: no snapshot taken"

M=/lib/modules
T=$M/.update-$REL
rm -rf "$T"
mkdir "$T"
tar -C "$T" -xzf "$MT" || { rm -rf "$T"; die "cannot unpack $MT"; }
[ -d "$T/$REL/kernel" ] || { rm -rf "$T"; die "$MT contains no kernel modules"; }
rm -rf "$M/$REL.previous"
[ ! -e "$M/$REL" ] || mv "$M/$REL" "$M/$REL.previous"
mv "$T/$REL" "$M/$REL"
rmdir "$T"
depmod -a "$REL" || die "depmod failed for $REL"
rm -rf "$M/$REL.previous"
sync
echo "modules installed: $M/$REL (kept: $M/$RUN)"

/usr/local/sbin/jmsc200a-kernel install "$B/boot-ml.img" ||
	die "the kernel was not installed; your current kernel is unchanged (modules for $REL remain in $M)"
echo
echo "Restart to start kernel $REL: sudo reboot"
echo "After about two minutes, check that it was confirmed: sudo jmsc200a-kernel status"
echo "If it does not start, the box returns to kernel $RUN automatically."
