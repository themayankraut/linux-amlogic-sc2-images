# Design: partitions, boot chain, fallbacks

## Partitions on the eMMC

| Partition | Size | Use | Written by the installer |
|---|---|---|---|
| `bootloader`, `tee`, `factory`, `cri_data`, `param`, `reserved`, `frp` | - | U-Boot, secure firmware, calibration | **never** |
| active boot, `vendor_boot_*`, `super`, `vbmeta*`, `dtbo_*` | - | stock Android | **never** |
| `env` | 8 MiB | U-Boot settings | Linux boot chain added; unlock state kept; both copies verified |
| inactive boot | 64 MiB | unused by running Android | kernels + device tree, see below |
| `cache` | 1.5 GiB | Android cache | **rescue system** (ext4), good-kernel copy, installer payload |
| `userdata` | rest | Android user data | **Linux system and your files** (btrfs) |
| `misc` | 2 MiB | Android recovery commands | only by *Return to stock* (factory-reset command) |

### Inactive boot layout (64 MiB)

`ro.boot.slot_suffix` and `active_slot` in both CRC-checked environment copies
must agree. Android `_a` selects `boot_b`; `_b` selects `boot_a`. Stage 1 checks
the backup serial, slot and both boot hashes before writing. The generated U-Boot
commands read the DTB and both kernels from that same partition. The initramfs
cross-checks `jboot=` against `blkdevparts=` (active boot read-only), then links
`/dev/jmsc200a-boot` to the selected partition for Debian and rescue.

| Offset | Content |
|---|---|
| 0 | **fallback** mainline kernel + initramfs (ANDROID! v2 image; the kernel of the installed release) |
| 24 MiB | **current** mainline kernel + initramfs (kernel updates go here) |
| 48 MiB | device tree of the **current** kernel (updated together with it) |
| 52 MiB | device tree of the **fallback** kernel (never changed by an update) |
| 56 MiB | last diagnostic log (kernel log or rescue/installer log), 1 MiB |
| 60 MiB | boot breadcrumbs of the initramfs |

No vendor (Android) kernel or vendor module is used or copied, so nothing per-unit or proprietary
has to be built at installation, except the Wi-Fi/Bluetooth firmware (see FIRMWARE.md).

## Boot chain (every power-on)

The U-Boot `env` gets `bootcmd = run linux_boot; run storeboot`. `linux_boot` keeps a counter
`linux_tries`; `jmsc200a-boot-ok.timer` triggers confirmation after two minutes of uptime.
`jmsc200a-boot-ok.service` runs after `multi-user.target` and resets the counter to 0.
If a trial is pending, only attempts 1 and 2 can confirm it; the fallback leaves the
marker and counter intact so the next restart reaches rescue.
As implemented in `tools/env-reference/mknative_env.py` and, byte-identical, in
`jmsc200a-env native` (which the installer runs on the box):

| `linux_tries` at power-on | sets | kernel | system |
|---|---|---|---|
| `linux_off=1` | - | - | stock Android |
| 4 | - | - | stock Android |
| 3 | 4 | fallback (+0) | **rescue** (`jroot=cache`) |
| 2 | 3 | fallback (+0) | main |
| 1 | 2 | current (+24M) | main |
| unset / 0 / other | 1 | current (+24M) | main |

- `linux_next=rescue` (one-shot, `jmsc200a-boot rescue`) starts the rescue system once.
- The rescue system, once it has started completely, sets 4 back to 3, so it stays the
  system started on power-on until it is left with `jmsc200a-boot linux` or a rollback.
- If loading fails or `bootm` returns, `run storeboot` starts Android in the same power-on.
- Each kernel boots with its own device tree: the current kernel (+24M) with the one at 48 MiB,
  the fallback kernel (+0, also the rescue system) with the one at 52 MiB. If the device tree
  read has no valid header, `mainline_boot` uses the one at 48 MiB.
- Extra kernel parameters (`linux_args`, beta3.1): after the standard `setenv bootargs ...`,
  `mainline_boot` runs `if test "x${linux_root}" = "x"; then setenv bootargs ${bootargs}
  ${linux_args}; fi`, so only the main system (attempts 1 to 3) gets them, never the rescue
  system (`linux_root=jroot=cache`). With no parameters the command line is exactly the beta3 one.
  If that `setenv` fails (for example too many words for U-Boot), the main system starts with
  the standard line. `mainline_boot` is 662 characters (beta3: 578; `linux_boot` 977).

### Kernel parameters and U-Boot's shell

U-Boot's (old) hush shell expands `${linux_args}` when the command runs and parses the whole
command **again** (`cli_hush.c`, `FLAG_REPARSING`). In that second pass `; $ & |` are ordinary
characters, so in mainline U-Boot an expanded value cannot start a command; quotes, `\` and `#`
still change the words or cause a syntax error, which skips that `setenv`.
`build/test-chain-hush.sh` runs the generated chain in a sandbox U-Boot with that parser and
checks it: ladder, rescue without parameters, and 14 injection attempts with values written into
the env directly (none runs a command). The vendor U-Boot's source is not available, so
the design does not rely on this: `jmsc200a-env`, the only writer, accepts for `linux_args` only
`[A-Za-z0-9_.,:=+/@-]` words separated by single spaces (at most 32 words, 256 characters, and a
kernel command line under 2048 bytes), and refuses the parameters the boot chain, the slot and
partition checks or the automatic recovery rely on (list in
[RECOVERY.md](RECOVERY.md#kernel-parameters); `jshell=1`, for example, would start the
initramfs debug shell). Other `linux_*` values are limited to one word of the same characters.
`jmsc200a-env args-check VALUE` runs the same check without writing.

The mainline initramfs (`tools/initramfs/mainline/init`) decides the root: `jroot=cache` mounts the
`cache` ext4 and switches into its `/debian` directory (rescue system); otherwise it applies a pending
rollback, performs a fresh installation if `userdata` is an empty btrfs, and switches into the btrfs
subvolume `@`. If nothing can be started it saves the kernel log in the inactive boot partition and restarts, so the
counter moves on.

### Android as the last resort

Android's fstab marks `userdata` as `formattable`: when Android finds Linux's btrfs there, it
formats the partition (like a factory reset). Reaching Android therefore **erases Linux**. That is
why the rescue system holds the counter at 3 once it has started, and why `jmsc200a-boot android`
asks for confirmation.

### U-Boot `env` copies

The vendor U-Boot's `saveenv` rewrites **only copy 0** of the two env copies. Copy 0 is the one
U-Boot reads, so it is authoritative. `jmsc200a-env set` accepts differing copies when both CRCs
are valid and copy 0 is unlocked: it takes copy 0, changes the requested `linux_*` variable,
writes **both** copies and reads them back.

### The one thing that must never happen: a damaged `env`

If both `env` copies were unreadable, U-Boot would fall back to built-in defaults that **mark the
bootloader as locked again**; the unlocked/rooted Android may then be refused. The fallbacks above do
not cover this; it is prevented instead:

- the new `env` is built on the box from the unit's own `env` (never a shipped file), changing only
  `bootcmd` and the `linux_*`, `mainline_boot`, `ml_*` variables; the unlock state is checked before
  and after;
- CRCs are computed and checked; both copies are written, read back and compared byte for byte,
  and the original is restored on any mismatch;
- the write and the reboot happen in the same root command (Android can rewrite `env`);
- Linux only changes `linux_*` variables, through the same checked writer, plus one exception:
  `jmsc200a-kernel args enable` (`jmsc200a-env upgrade-chain`) replaces `mainline_boot` once,
  only if it is byte for byte the beta3 chain for this box's slot (with the beta3 `bootcmd` and
  `linux_boot`), by the current one. On the main system, `jmsc200a-kernel args` changes nothing
  unless the rescue system on `cache` can restore the previous parameters (its trial repair knows
  them, its env tool checks them); the beta3 -> beta3.1 update replaces the rescue system's tools
  before the main system's for this reason, and never writes the env itself.

## Installation order

Android cannot erase `userdata` while it uses it, so:
1. **Stage 1, in Android** (`installer/box/stage1.sh`): inactive boot, rescue image on `cache` (with
   the stage-2 payload inside), the unit's firmware and the user's account files on `cache`, boot
   chain in `env` with `linux_tries=3`, reboot.
2. **Stage 2, rescue system** (`jmsc200a-autoinstall.service` -> `rootfs/jmsc200a-stage2.sh`):
   hashes the password, sets the rescue login, saves the good-kernel copy, `mkfs.btrfs` on
   `userdata`, `linux_tries=0`, reboot.
3. **Fresh install, mainline initramfs**: subvolumes `@`, `@home`, `@snapshots`; unpacks Debian,
   kernel modules and the unit's firmware; creates the user (`provision_user`); starts Linux.

## Kernel updates: always one good kernel behind

`jmsc200a-kernel install NEW.img` stores the image on `cache` as a trial and writes it to
`/dev/jmsc200a-boot`+24M. `jmsc200a-boot-ok.service` promotes it to the good kernel after a complete boot. If it
does not get there, the counter reaches the rescue system, whose `jmsc200a-trial-repair.service`
writes the good kernel back, resets the counter and restarts. In addition the fallback kernel at
`/dev/jmsc200a-boot`+0 is tried before the rescue system.

`jmsc200a-kernel install NEW.img NEW.dtb` (beta3 and later) does the same for a kernel and its
device tree together: the device tree is checked (header, size, `jio,jmsc200a`), saved on `cache`
as `trial.dtb`, written to +48M and read back. Confirmation needs both to match and promotes both
(`good-kernel/fire.dtb`); the repair writes both back. The fallback kernel and its device tree at
+52M stay as installed, so a bad update can never leave the fallback without a matching device
tree. Installations whose boot chain still loads one device tree for all kernels (beta2) refuse a
device tree update.

`jmsc200a-kernel args` (beta3.1) changes the extra kernel parameters the same way: the main system
must have confirmed its start, the parameters of the last confirmed start go to `cache` as
`args-trial`, then `linux_args` is written. `jmsc200a-boot-ok.service` removes the marker after
the next complete start; otherwise `jmsc200a-trial-repair.service` in the rescue system writes
the previous parameters back (checked again by `jmsc200a-env`), resets the counter and restarts.
Kernel updates and parameter changes are not accepted while the other one is on trial.

## Snapshots

| Subvolume | Mounted at | Snapshots |
|---|---|---|
| `@` | `/` | before every `apt` run, daily, by hand; newest 10 kept |
| `@home` | `/home` | never rolled back |
| `@snapshots` | `/.snapshots` | storage |

`jmsc200a-rollback <n>` writes a request to `cache`; the initramfs applies it before mounting `@`
(the old `@` is kept as `@-failed-<date>`). The snapshot list is mirrored to `cache` so the rescue
system can offer it too.

## Rescue system

Debian on `cache` (ext4, `/debian`), started with the fallback kernel. SSH as root with the password
chosen at installation (`jmsc200a-rescue.local`), systemd-networkd with DHCP on Ethernet, and the
tools: `jmsc200a-rollback`, `jmsc200a-kernel`, `jmsc200a-boot`, `jmsc200a-restore-stock`, btrfs and
ext4 tools. Diagnostics of each rescue start go to `/var/log/jmsc200a-boot.log` and `/dev/jmsc200a-boot`+56M.

## Returning to stock

`jmsc200a-restore-stock BACKUP_DIR --factory-reset` checks the backup's checksums, writes back
`env` and the inactive boot partition with read-back verification, and writes Android recovery's "wipe data + cache"
command to `misc`. The installer's *Return to stock Android* option runs it over SSH (box in Linux)
or adb (box in Android).
