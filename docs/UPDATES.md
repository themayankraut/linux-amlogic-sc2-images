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
beta2 to beta3 is a fresh installation):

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
