#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Build the kernel update bundle for installed systems.
#   build-update.sh VERSION KERNEL_DIR BOOT_ML_IMG OUT_DIR
#     KERNEL_DIR:  holds exactly one modules-<release>.tar.gz (same build as the image)
#     BOOT_ML_IMG: boot-ml.img of the release (kernel + initramfs)
# Writes OUT_DIR/jmsc200a-linux-update-VERSION.tar.gz and its .sha256.
set -euo pipefail
VER=$1; K=$(readlink -f "$2"); IMG=$(readlink -f "$3"); OUT=$(readlink -f "$4")
SRC=$(cd "$(dirname "$0")/.." && pwd)
case "$VER" in *[!0-9A-Za-z.-]*|'') echo "bad version"; exit 1 ;; esac
mapfile -t MT < <(ls "$K"/modules-*.tar.gz)
[ ${#MT[@]} = 1 ] || { echo "need exactly one modules tar in $K"; exit 1; }
REL=$(basename "${MT[0]}" .tar.gz); REL=${REL#modules-}
[ -z "$(tar -tzf "${MT[0]}" | grep -v -e "^$REL/" -e "^$REL\$" | head -n 1)" ] ||
	{ echo "modules tar has paths outside $REL/"; exit 1; }
NAME=jmsc200a-linux-update-$VER
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
S=$T/$NAME
mkdir "$S"
install -m 644 "$IMG" "$S/boot-ml.img"
install -m 644 "${MT[0]}" "$S/"
echo "$REL" > "$S/RELEASE"
echo "$VER" > "$S/VERSION"
install -m 755 "$SRC/rootfs/jmsc200a-update.sh" "$S/update.sh"
sed -i 's/\r$//' "$S/update.sh"
cat > "$S/README.txt" <<EOF
JMSC200A Linux $VER kernel update (kernel $REL)

For a box already running Debian installed with the JMSC200A installer.
Read docs/UPDATES.md in the release before you start.

  tar -xzf $NAME.tar.gz
  cd $NAME
  sudo ./update.sh
  sudo reboot

The old kernel stays installed and is restored automatically if the new
one does not start completely.
EOF
( cd "$S" && sha256sum boot-ml.img "modules-$REL.tar.gz" RELEASE VERSION update.sh README.txt > SHA256SUMS )
# the kernel in the image must be the one the modules belong to
bash -c "cd '$S' && ksz=\$(od -An -tu4 -j8 -N4 boot-ml.img | tr -d ' ') pg=\$(od -An -tu4 -j36 -N4 boot-ml.img | tr -d ' ') &&
	dd if=boot-ml.img bs=\$pg skip=1 count=\$(( (ksz + pg - 1) / pg )) 2>/dev/null | head -c \$ksz | gzip -dc 2>/dev/null |
	grep -a -m 1 -q 'Linux version $REL '" || { echo "boot-ml.img does not contain kernel $REL"; exit 1; }
mkdir -p "$OUT"
tar -C "$T" --owner=0 --group=0 --numeric-owner -czf "$OUT/$NAME.tar.gz" "$NAME"
( cd "$OUT" && sha256sum "$NAME.tar.gz" > "$NAME.tar.gz.sha256" && cat "$NAME.tar.gz.sha256" )
