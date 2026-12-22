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

You do not need to reinstall to get a new kernel. Each release from 0.1.0-beta2 on has an
update bundle next to the installer ZIP:

- `jmsc200a-linux-update-VERSION.tar.gz`: the kernel (`boot-ml.img`) and its modules
- `jmsc200a-linux-update-VERSION.tar.gz.sha256`: its checksum

The bundle updates the kernel and its modules only. Your files, settings, installed packages and
Wi-Fi/Bluetooth firmware stay as they are. Debian packages are updated separately with `apt`.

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
sudo jmsc200a-kernel install /path/to/boot-ml.img
sudo reboot
```

Use `jmsc200a-kernel install` on its own only for a `boot-ml.img` whose modules are already in
`/lib/modules/<release>`.

`install` checks the image, saves it on `cache` as a trial and writes it to the inactive boot partition. On the next
restart:

1. the new kernel boots;
2. after multi-user mode and at least two minutes of uptime on the trial kernel, it
   becomes the **good kernel** (copy on `cache`). Check with `sudo jmsc200a-kernel status`;
3. if it does not, the next power-cycles use the fallback kernel and then the rescue system, which
   puts the good kernel back into that partition, resets the boot counter and restarts.

So there is always a kernel known to work on your box.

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
