# Boot-settings reference implementation

`mknative_env.py` (with `ubootenv.py`) is the original, readable implementation of the Linux boot
chain that is added to a box's U-Boot `env`. The installer does not use it: on the box,
`jmsc200a-env native` (C, `tools/jmsc200a-env/`) builds the same env. Both must produce
**byte-identical** images; check after every change with

```
build/test-env.sh ENV_DUMP.img BLKDEVPARTS.txt
```

`ENV_DUMP.img` is a full 8 MiB dump of a box's `env` partition (for example `env.img` from an
installer backup), `BLKDEVPARTS.txt` one line `blkdevparts=...` from the box's Android
`/proc/cmdline`. Both are unit-specific: don't commit them.

`--beta3-chain` builds the chain beta3 installed (no `linux_args`); `test-env.sh` uses it to check
that `jmsc200a-env upgrade-chain` turns it into exactly the current chain. The chain itself runs
in a sandbox U-Boot with the same shell (no box) with

```
build/test-chain-hush.sh SANDBOX_U_BOOT ENV_DUMP.img BLKDEVPARTS.txt
```

where `SANDBOX_U_BOOT` is mainline U-Boot built with `sandbox_defconfig` and
`CONFIG_HUSH_OLD_PARSER=y`. `build/test-kernel-args.sh` (no inputs) checks `linux_args` with the
real tool on env files: accepted and refused values, `set`, `upgrade-chain`,
`jmsc200a-kernel args` and the rescue system's repair.
