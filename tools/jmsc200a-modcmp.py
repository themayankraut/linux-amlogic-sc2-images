#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Are two module trees of the same kernel release the same code?

  jmsc200a-modcmp.py NEW_DIR OLD_DIR

NEW_DIR, OLD_DIR: /lib/modules/<release> style trees. Exit 0 when both have the same kernel
modules (*.ko, same paths) and every pair is byte-identical once the GNU build-id note
(.note.gnu.build-id, a hash of the build) is blanked, and the module lists that depmod reads
(modules.order, modules.builtin) are identical. modules.builtin.modinfo (descriptions of the
code built into the kernel image) may only gain entries, for example parameters added to a
built-in driver; they are printed. Files that depmod generates are ignored. Exit 1 with the
differences otherwise, 2 on bad input.

A kernel update that keeps its release name can only leave the installed modules in place
(still used by the fallback kernel) when this holds.
"""
import os
import struct
import sys

LISTS = ("modules.order", "modules.builtin")
BUILTIN_INFO = "modules.builtin.modinfo"


def modules(root):
    out = set()
    base = os.path.join(root, "kernel")
    for d, _, files in os.walk(base):
        for f in files:
            if f.endswith(".ko"):
                out.add(os.path.relpath(os.path.join(d, f), root))
    return out


def blank_build_id(path):
    data = bytearray(open(path, "rb").read())
    if data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
        raise ValueError(f"{path}: not a 64-bit little-endian ELF file")
    shoff, = struct.unpack_from("<Q", data, 0x28)
    shentsize, shnum, shstrndx = struct.unpack_from("<HHH", data, 0x3A)
    if shentsize != 64 or shoff + shnum * 64 > len(data) or shstrndx >= shnum:
        raise ValueError(f"{path}: bad section headers")

    def sec(i):
        name, _, _, _, off, size = struct.unpack_from("<IIQQQQ", data, shoff + i * 64)
        return name, off, size

    _, stroff, strsize = sec(shstrndx)
    found = 0
    for i in range(shnum):
        name, off, size = sec(i)
        end = data.find(b"\0", stroff + name, stroff + strsize)
        if bytes(data[stroff + name:end]) == b".note.gnu.build-id":
            if off + size > len(data):
                raise ValueError(f"{path}: bad build-id section")
            data[off:off + size] = bytes(size)
            found += 1
    if found > 1:
        raise ValueError(f"{path}: {found} build-id sections")
    return bytes(data)


def main():
    if len(sys.argv) != 3 or not all(os.path.isdir(d) for d in sys.argv[1:]):
        print(__doc__.strip(), file=sys.stderr)
        return 2
    new, old = sys.argv[1:]
    mn, mo = modules(new), modules(old)
    diff = [f"only in the new tree: {m}" for m in sorted(mn - mo)]
    diff += [f"only in the installed tree: {m}" for m in sorted(mo - mn)]
    try:
        for m in sorted(mn & mo):
            if blank_build_id(os.path.join(new, m)) != blank_build_id(os.path.join(old, m)):
                diff.append(f"different code: {m}")
    except (OSError, ValueError) as e:
        print(f"cannot compare: {e}", file=sys.stderr)
        return 2
    for f in LISTS:
        a, b = os.path.join(new, f), os.path.join(old, f)
        if os.path.exists(a) or os.path.exists(b):
            if not (os.path.isfile(a) and os.path.isfile(b) and open(a, "rb").read() == open(b, "rb").read()):
                diff.append(f"different: {f}")
    a, b = os.path.join(new, BUILTIN_INFO), os.path.join(old, BUILTIN_INFO)
    if os.path.exists(a) or os.path.exists(b):
        if not (os.path.isfile(a) and os.path.isfile(b)):
            diff.append(f"missing: {BUILTIN_INFO}")
        else:
            na = [e for e in open(a, "rb").read().split(b"\0") if e]
            ob = [e for e in open(b, "rb").read().split(b"\0") if e]
            gone = set(ob) - set(na)
            if gone:
                diff.append(f"different: {BUILTIN_INFO} ({len(gone)} entries removed or changed)")
            for e in sorted(set(na) - set(ob)):
                print("built-in kernel code, added: " + e.decode("utf-8", "replace"))
    if not mn:
        diff.append("no kernel modules in the new tree")
    for d in diff[:20]:
        print(d)
    if len(diff) > 20:
        print(f"... {len(diff) - 20} more")
    print(f"{len(mn)} modules compared: {'same code (build-id only)' if not diff else 'DIFFERENT'}")
    return 1 if diff else 0


if __name__ == "__main__":
    sys.exit(main())
