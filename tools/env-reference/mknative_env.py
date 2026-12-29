#!/usr/bin/env python3
"""Build the "native Linux" U-Boot env image for a JMSC200A from its own env dump.

  mknative_env.py LIVE_ENV.img OUT.img [--tries N] [--disable] [--beta3-chain]

LIVE_ENV.img: a full 8 MiB dump of the unit's own env partition (both copies).
bootcmd = run linux_boot; run storeboot
linux_boot (every cold boot):
  linux_off=1            -> skip (Android)
  linux_tries 4          -> skip (Android; stays until reset)
  linux_tries 3          -> rescue system on cache (jroot=cache), fallback kernel, tries=4
  linux_tries 2          -> main system, fallback kernel (inactive+0), tries=3
  linux_tries unset/0/1  -> main system, current kernel (inactive+24M), tries+1
  linux_next=rescue      -> one-shot: rescue system on this boot
The main system resets linux_tries=0 after a successful boot (jmsc200a-boot-ok
service, via `jmsc200a-env set`). If anything in linux_boot fails or bootm
returns, `run storeboot` boots Android as before.
--disable restores bootcmd=run storeboot (keeps the linux_* vars).
--tries N sets the initial linux_tries (default 0; install stage 1 uses 3 so
the next boot is the rescue system, which finishes the installation).
linux_args (extra kernel parameters, main system only) starts empty.
--beta3-chain builds what beta3 installed (no linux_args), for tests of
`jmsc200a-env upgrade-chain`.

Safety: refuses unless the source env is unlocked (lock=10100000) and has the
Amlogic boot chain (storeboot/common_dtb_load/storeargs). Everything beyond the
two 64 KiB copies is preserved byte-for-byte. The result is checked (CRC,
unlock state, bootcmd) before the file is written.

Write the result with: jmsc200a-env write /dev/block/env NEW.img <md5 of live>
(the md5 precheck aborts if Android changed the env since the dump was taken).
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ubootenv as u  # noqa: E402  (ubootenv.py next to this file)

READ_SIZE = 0x1800000          # covers images up to 24 MiB; 0x3080000+size < 0x5000000
assert 0x3080000 + READ_SIZE < 0x5000000

LINUX_BOOT = (
    'if test "${linux_off}" = "1"; then echo linux_boot: off; else '
    'if test "${linux_tries}" = "4"; then echo linux_boot: failed 3x plus rescue, booting Android; else '
    'if test "${linux_tries}" = "3"; then setenv linux_tries 4; setenv linux_root jroot=cache; setenv linux_img 0x0; '
    'else if test "${linux_tries}" = "2"; then setenv linux_tries 3; setenv linux_root; setenv linux_img 0x0; '
    'else if test "${linux_tries}" = "1"; then setenv linux_tries 2; setenv linux_root; setenv linux_img 0x1800000; '
    'else setenv linux_tries 1; setenv linux_root; setenv linux_img 0x1800000; fi; fi; fi; '
    'if test "${linux_next}" = "rescue"; then setenv linux_root jroot=cache; setenv linux_img 0x0; setenv linux_next; fi; '
    'if fdt addr ${dtb_mem_addr}; then else run common_dtb_load; fi; '
    'if test "${outputmode}" = "576cvbs"; then setenv outputmode 1080p60hz; setenv hdmimode 1080p60hz; setenv vout_init enable; fi; '
    'run storeargs; saveenv; run mainline_boot; '
    'echo linux_boot: returned, booting Android; fi; fi;'
)

# Inactive boot partition: 0 = fallback mainline image (release kernel; rescue system and third
# main-system attempt), 24 MiB = current mainline image, 48 MiB = device tree of the current
# image (updated with it), 52 MiB = device tree of the fallback image (never updated).
ML_DTB_OFF = 0x3000000
ML_FB_DTB_OFF = 0x3400000
ML_ARGS = ("console=ttyS0,921600n8 rw panic=10 loglevel=7 clk_ignore_unused pd_ignore_unused "
           "coherent_pool=2M softlockup_panic=1 hardlockup_panic=1 "
           "sysctl.kernel.panic_on_rcu_stall=1 "
           "jkernel=mainline")
# beta3 chain (paired device trees, no extra kernel parameters); kept to recognise and test it
MAINLINE_BOOT_B3 = (
    f'setenv linux_dtb {ML_DTB_OFF:#x}; if test "${{linux_img}}" = "0x0"; then setenv linux_dtb {ML_FB_DTB_OFF:#x}; fi; '
    'if store read ${dtb_mem_addr} @BOOT@ ${linux_dtb} 0x40000; then '
    f'if fdt addr ${{dtb_mem_addr}}; then else store read ${{dtb_mem_addr}} @BOOT@ {ML_DTB_OFF:#x} 0x40000; fi; '
    f'if store read ${{loadaddr_kernel}} @BOOT@ ${{linux_img}} {READ_SIZE:#x}; then '
    'fdt addr ${dtb_mem_addr}; '
    'setenv bootargs ${ml_args} ${ml_parts} mac=${mac} ${linux_root} jboot=@BOOT@ linux_tries=${linux_tries}; '
    'bootm ${loadaddr_kernel}; fi; fi; '
    'echo mainline_boot: returned, reloading vendor dtb; run common_dtb_load; run storeargs;'
)
# Extra kernel parameters (linux_args, validated by jmsc200a-env) for the main system only:
# the rescue system (linux_root=jroot=cache) never gets them. If this setenv fails, bootargs
# keep the standard line.
ML_ARGS_STEP = 'if test "x${linux_root}" = "x"; then setenv bootargs ${bootargs} ${linux_args}; fi; '
MAINLINE_BOOT = MAINLINE_BOOT_B3.replace('bootm ${loadaddr_kernel}; fi; fi; ',
                                         ML_ARGS_STEP + 'bootm ${loadaddr_kernel}; fi; fi; ')
assert MAINLINE_BOOT.count(ML_ARGS_STEP) == 1


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    src, out = sys.argv[1], sys.argv[2]
    disable = "--disable" in sys.argv
    tries = "0"
    if "--tries" in sys.argv:
        tries = sys.argv[sys.argv.index("--tries") + 1]
        assert tries in ("0", "1", "2", "3"), "tries must be 0-3"
    raw, env, order, _ = u.load(src)
    assert env.get("lock") == "10100000", "lock var missing or changed; refusing"
    assert "storeboot" in env and "common_dtb_load" in env and "storeargs" in env
    assert env.get("loadaddr_kernel") == "0x3080000", "unexpected loadaddr_kernel"
    assert env.get("dtb_mem_addr") == "0x1000000", "unexpected dtb_mem_addr"

    def put(k, v):
        if k not in env:
            order.append(k)
        env[k] = v

    if disable:
        put("bootcmd", "run storeboot")
    else:
        slot = env.get("active_slot")
        if slot not in ("_a", "_b"):
            sys.exit("invalid active slot")
        for offset in u.OFFSETS:
            valid, other, _ = u.parse_copy(raw[offset:offset + u.COPY])
            if not valid or other.get("active_slot") != slot or other.get("lock") != "10100000":
                sys.exit("inconsistent slot, lock or CRC")
        boot = "boot_b" if slot == "_a" else "boot_a"
        put("linux_boot", LINUX_BOOT)
        b3 = "--beta3-chain" in sys.argv
        put("mainline_boot", (MAINLINE_BOOT_B3 if b3 else MAINLINE_BOOT).replace("@BOOT@", boot))
        put("ml_args", ML_ARGS)
        if "--ml-parts" in sys.argv:
            parts = open(sys.argv[sys.argv.index("--ml-parts") + 1]).read().strip()
            assert re.match(r"blkdevparts=mmcblk[0-9]:", parts) and len(parts) < 1024, "bad ml_parts"
            put("ml_parts", parts)
        assert "ml_parts" in env, "pass --ml-parts FILE (the unit's partition table)"
        for name in ("boot_a", "boot_b"):
            suffix = "" if name == boot else "ro"
            if re.findall(r"\(" + name + r"\)([^,]*)", env["ml_parts"]) != [suffix]:
                sys.exit("boot partition map disagrees with active slot")
        put("bootcmd", "run linux_boot; run storeboot")
        put("linux_tries", tries)
        if not b3:
            put("linux_args", "")
    # the one-shot test chain must not stay armed
    if "update_orig" in env:
        put("update", env["update_orig"])
    copy = u.build_copy(env, order)
    buf = bytearray(raw)
    for o in u.OFFSETS:
        buf[o:o + u.COPY] = copy
    open(out, "wb").write(buf)
    _, env2, _, crcs = u.load(out)
    assert all(crcs) and env2["lock"] == "10100000" and env2["bootcmd"] == env["bootcmd"]
    print(f"wrote {out}: bootcmd={env2['bootcmd']!r} linux_tries={env2.get('linux_tries')} "
          f"linux_boot={len(env2.get('linux_boot', ''))} chars")


if __name__ == "__main__":
    main()
