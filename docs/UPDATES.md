# Updates, snapshots and rollback

## System updates (Debian packages)

Update as on any Debian system:

```
sudo apt update
sudo apt upgrade
```

Before every `apt` run a btrfs snapshot of the system is taken automatically, and one daily after a
good boot. The last 10 are kept.

Avoid:
- Debian kernel packages (`linux-image-*`): they cannot boot on this box. They are blocked by an
  apt pin (`/etc/apt/preferences.d/jmsc200a-no-debian-kernel`); kernels come from this project.
- changing `/etc/fstab` or the partitions on the eMMC;
- editing the U-Boot settings by hand (`fw_setenv` and similar). See DESIGN.md, "The one thing that
  must never happen".

## Upgrading an installed box to a new release

Normally you do not need to reinstall to get a new kernel (**beta2 to beta3 is the exception**,
see [Beta2 to beta3](#beta2-to-beta3)). Releases that can be installed as an update have an
update bundle next to the installer ZIP (0.1.0-beta2 had one; **0.1.0-beta3 has none**, because
beta2 to beta3 is a fresh installation; **0.1.0-beta3.1 has one for beta3 installations**, see
[Beta3 to beta3.1](#beta3-to-beta31)):

- `jmsc200a-linux-update-VERSION.tar.gz`: the kernel (`boot-ml.img`) and its modules
- `jmsc200a-linux-update-VERSION.tar.gz.sha256`: its checksum

**From beta3 on, updates can also replace the device tree.** A beta3 installation gives each
kernel its own device tree: the new kernel and its new device tree are tried together, and if
they do not start completely, the rescue system puts both old ones back. The fallback kernel
keeps the device tree it was installed with. So the beta2-to-beta3 reinstall should not be
needed again for later releases. `sudo jmsc200a-kernel status` shows
`device tree updates: supported` on such an installation. *Tested on the box:* a real kernel and
device tree update was confirmed after the two-minute check, and the fallback device tree stayed
untouched. See [Kernel updates](#kernel-updates) for the command.

### Beta3 to beta3.1

A beta3 installation (server or Desktop) is updated in place with
`jmsc200a-linux-update-0.1.0-beta3.1.tar.gz` and its checksum file
`jmsc200a-linux-update-0.1.0-beta3.1.tar.gz.sha256`, both on the
[v0.1.0-beta3.1 release page](https://github.com/themayankraut/linux-amlogic-sc2-images/releases/tag/v0.1.0-beta3.1).
One bundle serves server and Desktop installations.
Your files, settings and installed packages stay. A beta2 installation cannot use it: install
beta3.1 with the installer ([Beta2 to beta3](#beta2-to-beta3) describes the way).

The update brings, in this order, each step checked before the next:

1. a `before-update` snapshot of the system;
2. Debian's `firmware-realtek` (Wi-Fi and Bluetooth firmware of the RTL8822CS; **needs Internet**);
3. the rescue system's tools on the cache partition: the env tool, `jmsc200a-kernel`, the trial
   repair (it can now restore kernel parameters), the diagnostics and the eMMC identity tool;
4. the main system's tools: the env tool, `jmsc200a-kernel` (now with `args`), the boot
   confirmation and `jmsc200a-emmc-id`;
5. the beta3.1 kernel and its device tree, **as a trial** (as in [Kernel updates](#kernel-updates)).
   The kernel keeps the release name `7.3.9-jmsc200a-b3`: `update.sh` checks that its modules are
   the same code as the ones already installed (main and rescue system), so they stay in place for
   the fallback kernel too. If they are not, it refuses and changes nothing.

The rescue system is updated before the main system, so whenever the main system can change
kernel parameters, the rescue system can undo a change that does not start. The update **does not
change the boot settings** (U-Boot env). To use [kernel parameters](RECOVERY.md#kernel-parameters)
afterwards, run `sudo jmsc200a-kernel args enable` once (it changes one boot setting, checked,
and only on a beta3 installation in a safe state). Until the rescue system is updated,
`jmsc200a-kernel args` refuses to change anything.

Before you start: see [Before you start](#before-you-start). The box also needs Internet for
`firmware-realtek` and 100 MB free. On the box, as your normal user:

```sh
cd ~
wget https://github.com/themayankraut/linux-amlogic-sc2-images/releases/download/v0.1.0-beta3.1/jmsc200a-linux-update-0.1.0-beta3.1.tar.gz
wget https://github.com/themayankraut/linux-amlogic-sc2-images/releases/download/v0.1.0-beta3.1/jmsc200a-linux-update-0.1.0-beta3.1.tar.gz.sha256
sha256sum -c jmsc200a-linux-update-0.1.0-beta3.1.tar.gz.sha256
tar -xzf jmsc200a-linux-update-0.1.0-beta3.1.tar.gz
cd jmsc200a-linux-update-0.1.0-beta3.1
sudo ./update.sh --check      # checks everything and prints the plan; changes nothing
sudo ./update.sh
sudo reboot                   # only if update.sh says "Restart with: sudo reboot"
```

After the restart, wait about two minutes, then:

```sh
sudo jmsc200a-kernel status       # trial kernel: none = the new kernel is now the good kernel
sudo jmsc200a-kernel args show    # rescue system: restores the previous parameters after a failed start
cd ~/jmsc200a-linux-update-0.1.0-beta3.1
sudo ./update.sh                  # This box is already up to date (0.1.0-beta3.1); nothing to do.
```

`update.sh` can be run again at any time: what is already current is left alone. The log is
`/var/log/jmsc200a-update.log`.

**If something goes wrong:**

- The new kernel does not start: nothing to do, the box falls back to the good kernel
  ([If the new kernel does not start](#if-the-new-kernel-does-not-start)).
- `update.sh` stops with an error: it says what was changed. A failure while replacing the tools
  puts that system's previous tools back. Fix the cause (for example Internet) and run it again.
- To go back to the beta3 tools of the **main system**: `sudo jmsc200a-rollback --list`, then
  `sudo jmsc200a-rollback <number of the before-update snapshot>` and restart. The beta3 tools
  of the main system were also kept in `/var/lib/jmsc200a/update-backup-0.1.0-beta3.1/`.
  Clear kernel parameters first (`sudo jmsc200a-kernel args clear`).
- To go back to the beta3 tools of the **rescue system**: `sudo ./update.sh --restore-rescue`
  in the bundle folder. It refuses while kernel parameters are set, because the beta3 rescue
  system cannot restore them.
- `firmware-realtek` stays installed; remove it with `sudo apt remove firmware-realtek` if you
  want to.

| Message | Meaning |
|---|---|
| `boot not confirmed` | wait two minutes after start-up and run it again |
| `this is a beta2 installation` | install beta3.1 with the installer instead |
| `boot settings older than beta3` | installed with beta2 boot settings: install beta3.1 with the installer |
| `the boot settings are not in a safe state` | do not continue; report the output of `sudo jmsc200a-env check /dev/env` |
| `a trial kernel is pending` / `new kernel parameters are pending` | restart, wait two minutes, run it again |
| `not the same code as the installed ones` | this kernel cannot be installed as an update on this box; report it |
| `apt-get update failed`, `apt offers no firmware-realtek`, `installing firmware-realtek failed` | the box needs Internet for this step; if it has Internet, check that `/etc/apt/sources.list` has `non-free-firmware` (it is there after a normal installation). Nothing but the snapshot was done; run `update.sh` again |
| `bundle files are damaged` | download the bundle again and check its `.sha256` |
| `run this on the installed JMSC200A system` | you are in the rescue system or not on the box; start Debian first |

### Beta2 to beta3

> [!IMPORTANT]
> **Beta2 to beta3 is a fresh installation.** There is no beta3 update bundle.

The update tool replaces only the kernel image.
The bootloader loads a separate device tree (the description of the box's hardware) that the
current, fallback and rescue kernels all share, and the update cannot safely replace it. Beta3
needs a new device tree for the video decoder, LED, pinhole, USB and other parts, so a beta3
kernel with the beta2 device tree would be missing them.

A fresh installation erases Linux on the box, including `/home`. Before you start:

1. Copy everything you want to keep off the box (for example with `scp` or `rsync`).
2. Keep your installer folder and the backup from the original installation.
3. Return the box to Android: run your old installer, choose **3) Return to stock Android** and
   use the original backup ([RECOVERY.md](RECOVERY.md)).
4. Make sure root access works in Android again (adb as root, `rootshell2.jar` or Magisk `su`).
   **Getting root is up to you**; see [Root access](INSTALL.md#root-access).
5. Install beta3 with the beta3 ZIP as described in [INSTALL.md](INSTALL.md), choosing
   **1) Install Linux**. The installer makes a new backup.

The rest of this section describes a beta2-to-beta3 update bundle that was built for testing only.
It is not published and is not a supported way from beta2 to beta3.

The beta2 bundle updates only the kernel and modules. **Beta2 to beta3 Server** also
installs board services, HDMI audio and WirePlumber configuration, the CPU rate
limit, a Mesa backports preference, the OTG USB port tool `jmsc200a-usb-mode`
(port starts as a host; see [USB.md](USB.md)) and missing Debian dependencies (Internet required).
Right after the update, and again on the next boot while either decoder file is
missing, `jmsc200a-vendorfw` reads the Android vendor partition read-only. With
`libva2` present (or `--media`) the VA-API driver is selected system-wide
(`/etc/environment.d/50-jmsc200a-vaapi.conf`). OP-TEE can write authenticated RPMB data
through the non-emulating supplicant.

For tests only: use the steps below with `0.1.0-beta3` in place of `0.1.0-beta2`, starting from
`uname -r` = `7.3.9-jmsc200a`. The result should be `7.3.9-jmsc200a-b3`.
The updater adds the VA-API driver if `libva2` is installed and the HEVC crop fix
for existing GStreamer plugins-bad before 1.26.5. To add both stacks on a bare
server use `sudo ./update.sh --media` instead (allow at least 1 GiB free).

If the updater fails, check `/var/log/jmsc200a-update.log` and kernel status
before rebooting. The updater restores replaced board files and module trees on
installation errors. Debian package changes may remain. Automatic kernel
fallback after a failed boot leaves userspace in place. Use the `before-update`
snapshot for userspace rollback **only after the previous kernel is restored**.

### Before you start

- The box runs the installed Debian (not the rescue system) and has been up for at least two
  minutes. `sudo jmsc200a-kernel status` should show `trial kernel: none`.
- Keep your installer folder and backup from the original installation. They are still your
  way back to Android.
- Use a stable power supply. Do not unplug the box while the update runs.

### Steps (example: beta1 to beta2)

On the box, as your normal user:

```sh
cd ~
wget https://github.com/themayankraut/linux-amlogic-sc2-images/releases/download/v0.1.0-beta2/jmsc200a-linux-update-0.1.0-beta2.tar.gz
wget https://github.com/themayankraut/linux-amlogic-sc2-images/releases/download/v0.1.0-beta2/jmsc200a-linux-update-0.1.0-beta2.tar.gz.sha256
sha256sum -c jmsc200a-linux-update-0.1.0-beta2.tar.gz.sha256
tar -xzf jmsc200a-linux-update-0.1.0-beta2.tar.gz
cd jmsc200a-linux-update-0.1.0-beta2
sudo ./update.sh
sudo reboot
```

Stop if `sha256sum -c` does not print `OK`. You can also download both files on a PC and copy
them over with `scp`.

`update.sh` checks the bundle, takes a system snapshot (`before-update`), installs the new kernel
modules **next to** the current ones and then runs `jmsc200a-kernel install` with the new
`boot-ml.img`. Nothing is written to the boot partition if any check fails.

After the restart, wait about two minutes, then check:

```sh
uname -r                      # 7.3.9-jmsc200a for beta2 (beta1 was 7.3.9-jmsc200a+)
sudo jmsc200a-kernel status   # trial kernel: none = the new kernel is now the good kernel
```

### If the new kernel does not start

You don't have to do anything. The box falls back as described under *Kernel updates* below
and ends up on your previous kernel, whose modules are still installed. Then report the problem
with the output of `sudo jmsc200a-kernel status` and `journalctl -b -1 -k` if available.

### Cleaning up

The previous kernel's modules stay in `/lib/modules` because the fallback kernel and the
automatic recovery can still start it. Leave them in place. They use about 60 MB.

### Messages from update.sh

| Message | Meaning |
|---|---|
| `this boot is not confirmed yet` | wait two minutes after start-up and run it again |
| `a trial kernel is already pending` | restart first; the previous update has not been confirmed yet |
| `bundle files are damaged` | download the bundle again and check its `.sha256` |
| `kernel ... is already running` | this update is already installed |
| `run this on the installed Debian system` | you are in the rescue system; start Debian first |

## Kernel updates

Kernels come from this project, built from the published source
([linux-amlogic-sc2](https://github.com/themayankraut/linux-amlogic-sc2)). The update bundle above
is the normal way to install them, because it brings the matching modules. `jmsc200a-kernel`
is the lower-level tool it uses:

```
sudo jmsc200a-kernel status
sudo jmsc200a-kernel install /path/to/boot-ml.img                # kernel only
sudo jmsc200a-kernel install /path/to/boot-ml.img /path/to/fire.dtb   # kernel and device tree (beta3 and later)
sudo reboot
```

Use `jmsc200a-kernel install` on its own only for a `boot-ml.img` whose modules are already in
`/lib/modules/<release>`.

`install` checks the image (and the device tree, if given), saves it on `cache` as a trial and
writes it to the inactive boot partition. On the next restart:

1. the new kernel boots (with the new device tree, if given);
2. after multi-user mode and at least two minutes of uptime on the trial kernel, it
   becomes the **good kernel** (copy on `cache`), together with its device tree. Check with
   `sudo jmsc200a-kernel status`;
3. if it does not, the next power-cycles use the fallback kernel and then the rescue system, which
   puts the good kernel and its device tree back into that partition, resets the boot counter and
   restarts.

So there is always a kernel known to work on your box. The fallback kernel and its own device tree
are never changed by an update. On a beta2 installation `install` refuses a device tree.

## Snapshots

| Command | What it does |
|---|---|
| `sudo jmsc200a-rollback --list` | list system snapshots (date and reason: `daily`, `manual`, `apt`) |
| `sudo jmsc200a-snapshot` | take a snapshot by hand (reason `manual`; `sudo jmsc200a-snapshot before-docker` for your own word) |
| `sudo jmsc200a-rollback <number>` | make that snapshot the system on the next start; the current state is kept as `@-failed-<date>` |

Rollback affects only the system (`/`). Your files in `/home` are never rolled back. Snapshots are
not a backup of your files: copy important data off the box.

Not available yet: automatic rollback when the system fails to start (use the rescue system), and
deleting old `@-failed-*` subvolumes automatically
(`sudo mount /dev/userdata /mnt && sudo btrfs subvolume delete /mnt/@-failed-<date>`).
