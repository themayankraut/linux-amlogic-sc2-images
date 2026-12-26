#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""
Copy the video decoder files from the box's own Android vendor partition.

The SC2 video decoder runs signed microcode that the secure world loads, and
the secure world loads it through a trusted application. Both files belong to
the box's Android build and are not redistributable, so they are copied from
the box itself at install time:

    /vendor/lib/firmware/video/video_ucode.bin -> /lib/firmware/video_ucode.bin
    /vendor/lib/teetz/<uuid>.ta                -> /lib/optee_armtz/<uuid>.ta

Android keeps vendor inside the dynamic "super" partition. This parses the
super partition table (LP metadata), maps vendor_a or vendor_b READ-ONLY with
device-mapper, mounts it read-only (no journal replay) and copies the files.
Nothing on the eMMC is written.

    jmsc200a-vendorfw.py [--super /dev/disk/by-partlabel/super] [--root /]
                         [--dry-run]
"""
import argparse
import hashlib
import os
import struct
import subprocess
import sys
import tempfile

TA_UUID = "526fc4fc-7ee6-4a12-96e3-83da9565bce8"
FILES = [
    ("lib/firmware/video/video_ucode.bin", "lib/firmware/video_ucode.bin"),
    ("lib/teetz/%s.ta" % TA_UUID, "lib/optee_armtz/%s.ta" % TA_UUID),
]
GEOMETRY_MAGIC = 0x616C4467
HEADER_MAGIC = 0x414C5030
LP_RESERVED = 4096
TARGET_LINEAR = 0


def log(msg):
    print("vendorfw: " + msg, flush=True)


def read_at(dev, off, size):
    with open(dev, "rb") as f:
        f.seek(off)
        return f.read(size)


def lp_partitions(dev):
    """Return {name: [(start_byte, size_byte), ...]} from metadata slot 0."""
    g = read_at(dev, LP_RESERVED, 4096)
    magic, = struct.unpack_from("<I", g, 0)
    if magic != GEOMETRY_MAGIC:
        raise SystemExit("not an Android super partition (geometry magic %08x)" % magic)
    meta_max, = struct.unpack_from("<I", g, 40)
    off = LP_RESERVED + 2 * 4096                     # primary metadata, slot 0
    h = read_at(dev, off, 256)
    hmagic, major, minor, hsize = struct.unpack_from("<IHHI", h, 0)
    if hmagic != HEADER_MAGIC:
        raise SystemExit("bad LP metadata header %08x" % hmagic)
    tables_size, = struct.unpack_from("<I", h, 44)
    p_off, p_n, p_sz, e_off, e_n, e_sz = struct.unpack_from("<6I", h, 80)
    t = read_at(dev, off + hsize, tables_size)
    ext = [struct.unpack_from("<QIQI", t, e_off + i * e_sz) for i in range(e_n)]
    parts = {}
    for i in range(p_n):
        name, _attr, first, num, _grp = struct.unpack_from("<36sIIII", t, p_off + i * p_sz)
        name = name.rstrip(b"\0").decode()
        segs = []
        for nsec, ttype, data, _src in ext[first:first + num]:
            if ttype != TARGET_LINEAR:
                segs = None                         # zero/other targets: skip
                break
            segs.append((data * 512, nsec * 512))
        if segs:
            parts[name] = segs
    return parts


def run(*cmd, check=True):
    return subprocess.run(cmd, check=check, capture_output=True, text=True)


def map_readonly(dev, name, segs):
    """dm-linear over the segments, read-only. Returns /dev/mapper path."""
    table, pos = [], 0
    for start, size in segs:
        table.append("%d %d linear %s %d" % (pos // 512, size // 512, dev, start // 512))
        pos += size
    run("dmsetup", "create", "--readonly", name, "--table", "\n".join(table))
    run("dmsetup", "mknodes", name, check=False)    # no udev (rescue, WSL)
    return "/dev/mapper/" + name


def check_file(dst_name, data):
    if dst_name.endswith(".bin"):
        # signed package: 256-byte signature, then the container
        if len(data) < 4096:
            return "too small"
    elif dst_name.endswith(".ta"):
        if len(data) < 1024:
            return "too small"
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--super", default="/dev/disk/by-partlabel/super")
    ap.add_argument("--root", default="/")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()

    parts = lp_partitions(a.super)
    cands = [n for n in ("vendor_b", "vendor_a", "vendor") if n in parts]
    if not cands:
        raise SystemExit("no vendor partition with data in super (Android removed?)")
    for name in cands:
        dm = "jmsc200a-vfw-%s" % name
        mnt = tempfile.mkdtemp(prefix="vendorfw-")
        mapped = False
        try:
            path = map_readonly(a.super, dm, parts[name])
            mapped = True
            r = run("mount", "-t", "ext4", "-o", "ro,noload", path, mnt, check=False)
            if r.returncode:
                log("%s: mount failed: %s" % (name, r.stderr.strip()))
                continue
            try:
                found = []
                for src, dst in FILES:
                    p = os.path.join(mnt, src)
                    if not os.path.isfile(p):
                        log("%s: missing /vendor/%s" % (name, src))
                        break
                    data = open(p, "rb").read()
                    bad = check_file(dst, data)
                    if bad:
                        log("%s: /vendor/%s %s" % (name, src, bad))
                        break
                    found.append((dst, data))
                if len(found) != len(FILES):
                    continue
                for dst, data in found:
                    out = os.path.join(a.root, dst)
                    log("%s -> /%s (%d bytes, sha256 %s)" %
                        (name, dst, len(data), hashlib.sha256(data).hexdigest()[:16]))
                    if not a.dry_run:
                        os.makedirs(os.path.dirname(out), exist_ok=True)
                        tmp = out + ".new"
                        with open(tmp, "wb") as f:
                            f.write(data)
                        os.chmod(tmp, 0o644)
                        os.replace(tmp, out)
                return 0
            finally:
                run("umount", mnt, check=False)
        finally:
            if mapped:
                run("dmsetup", "remove", dm, check=False)
            os.rmdir(mnt)
    raise SystemExit("video decoder files not found in the vendor partition")


if __name__ == "__main__":
    sys.exit(main())
