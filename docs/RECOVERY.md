# Recovery: when something goes wrong

First: **don't panic, and don't write anything to the box by hand.** Power-cycling the box moves on
to the next fallback by itself. **Never power-cycle during an installation**, even if the TV shows
only the boot logo for 15 minutes or more (see [INSTALL.md, step 4](INSTALL.md#step-4-wait)).

"Power-cycle" below means: unplug the power adapter, wait 10 seconds, plug it back in, then wait
3 minutes.

## The boot ladder

Every power-on counts. The main system confirms a boot only after reaching multi-user
mode and at least two minutes of uptime. Restarting earlier counts as another attempt,
even if a login prompt was visible. Never interrupt an installation or update.

| Attempt | What starts |
|---|---|
| 1st and 2nd | Linux with the current kernel |
| 3rd | Linux with the fallback kernel (the kernel of the release you installed) |
| 4th | the **rescue system** on the cache partition |
| 5th | **stock Android**, only if the rescue system did not start either - this erases Linux (case D) |

Once the rescue system has started completely, further power-ons start it again (not Android)
until you leave it with `jmsc200a-boot linux` or a rollback.

## Which case are you in?

| What you see | Case |
|---|---|
| Linux was working, now it does not come up | [A](#a-linux-does-not-start) |
| Linux starts but something is broken after an update or a change | [B](#b-linux-starts-but-is-broken) |
| You need an extra kernel parameter (for example `meson_gx_mmc.no_hs400=1`) | [Kernel parameters](#kernel-parameters) |
| The installation did not finish (Android came back) | [C](#c-the-installation-did-not-finish) |
| Android starts instead of Linux after it was working | [D](#d-android-starts-instead-of-linux) |
| Nothing starts at all after several power-cycles | [E](#e-nothing-starts) |
| You want Android back for good | [Returning to stock Android](#returning-to-stock-android) |

## A. Linux does not start

1. Power-cycle the box. The fallback kernel is tried on the 3rd attempt, the rescue system on the
   4th. Wait 3 minutes after each power-on: the rescue system answers as `jmsc200a-rescue.local`
   or shows a login on the TV. Once it is up, it stays the system started on power-on.
2. If a kernel update was on trial (`jmsc200a-kernel install`), a working fallback on the
   third attempt leaves the trial pending. Restart once more. The rescue system restores the good
   kernel (and its device tree, if the update brought one) automatically and restarts into Linux. Nothing to do; the reason is in
   `/var/log/jmsc200a-trial.log` on the rescue system. The same happens after a change of the
   [kernel parameters](#kernel-parameters): the rescue system restores the previous ones.
3. Otherwise log in to the rescue system: `ssh root@jmsc200a-rescue.local` (password: the one you
   chose at installation) or on the TV. There you can:
   - roll back the system: `jmsc200a-rollback --list`, then `jmsc200a-rollback <number>` (case B);
   - look at the logs of the failed start: `/var/log/jmsc200a-boot.log`;
   - go back to Linux: `jmsc200a-boot linux`, then `reboot`.

From a working Linux you can also start the rescue system on purpose once:
`sudo jmsc200a-boot rescue`, then `sudo reboot`.

## B. Linux starts but is broken

Typical causes: an upgrade went wrong, a package was removed, a configuration file was edited.

1. List the snapshots: `sudo jmsc200a-rollback --list`. A snapshot is taken before every `apt` run
   and once a day; the last 10 are kept.
2. Choose the newest snapshot from before the problem: `sudo jmsc200a-rollback <number>`, then
   `sudo reboot`. The swap happens on the next start; the broken system is kept as
   `@-failed-<date>`.
3. If Linux does not start any more, use the rescue system (case A) and run the same commands there.

Your files in `/home` are **not** changed by a rollback. Only the system is.

## Kernel parameters

Some problems are worked around with an extra kernel parameter, for example
`meson_gx_mmc.no_hs400=1` (eMMC at a lower speed, with the beta3.1 kernel). Set them on the box,
as root:

| Command | What it does |
|---|---|
| `sudo jmsc200a-kernel args` | shows the parameters and whether this start uses them |
| `sudo jmsc200a-kernel args add meson_gx_mmc.no_hs400=1` | adds one (replaces one of the same name) |
| `sudo jmsc200a-kernel args remove meson_gx_mmc.no_hs400` | removes one |
| `sudo jmsc200a-kernel args set "quiet loglevel=4"` | replaces all |
| `sudo jmsc200a-kernel args clear` | removes all |

Then `sudo reboot`. The parameters are added at the end of the main system's kernel command line
(check with `cat /proc/cmdline`). **The rescue system never uses them**, so a bad parameter
cannot lock you out:

- If Linux does not start completely with the new parameters, the box tries once more (the
  fallback kernel, also with them), then starts the rescue system. It restores the previous
  parameters and restarts Linux by itself, as after a failed kernel update
  (`/var/log/jmsc200a-trial.log`). If the box stops without restarting (the picture does not
  change for 5 minutes), power-cycle it: every power-on counts.
- A change is accepted only after the current start was confirmed (two minutes after starting)
  and not while a kernel update is on trial. Several changes before the next restart are tested
  together; the rescue system goes back to the parameters of the last confirmed start.
- Allowed: letters, digits and `_ . , : = + / @ -`, parameters separated by single spaces, at
  most 32 parameters and 256 characters. Refused, because the boot chain or the recovery depends
  on them: `root`, `rootfstype` and the other root options, `ro`, `rw`, `init`, `rdinit`,
  `initrd`, `console`, `earlycon`, `panic`, `nowatchdog` and the lockup settings,
  `sysctl.kernel.*` (use `/etc/sysctl.d`), `mac`, `blkdevparts`, names starting with `linux_`,
  `ml_` or `jmsc200a`, and names without a dot that start with `j` (the boot chain's own `jboot`,
  `jroot`, `jkernel`, `jshell`).
- In the rescue system the same commands change the parameters directly (no trial); then
  `jmsc200a-boot linux` and `reboot`.

**Installed with beta3:** first update the box to beta3.1
([UPDATES.md](UPDATES.md#beta3-to-beta31)): a beta3 rescue system cannot restore kernel
parameters, so until it is updated `jmsc200a-kernel args` changes nothing and says so. The boot
settings do not pass kernel parameters yet either, and `jmsc200a-kernel args` says so.
`sudo jmsc200a-kernel args enable` updates them once. It changes
one boot setting (`mainline_boot`) and only if it is exactly the one beta3 installed and the
settings are in a safe state; both copies are written and read back. Older installations
(beta2) are refused: install the current release with the installer instead. A fresh
installation starts with no extra parameters.

## C. The installation did not finish

Android came back during the installation, or the installer printed STOPPED.

- **STOPPED before "Stage 1"**: nothing was changed. Fix what the message says and run the installer
  again.
- **STOPPED in stage 1**: the box was not restarted. Stage 1 writes only the inactive boot partition
  and `cache`, and changes the boot settings only as its very last step after all checks. Run the
  installer again; it continues with your existing backup. Exception: if an earlier installation
  attempt got past stage 1, stage 1 now stops with *"boot_a (or boot_b) differs from the verified
  backup; take a fresh backup"*. **Don't take a fresh backup** in that case (it would contain Linux,
  not stock Android). Do as described in the next point instead.
- **Android came back after stage 1** (usually because the box lost power during the
  installation): if the power was cut before Android's user data was erased, Android starts with
  your apps; otherwise Android erases its user data itself and starts like after a factory reset.
  Either way Android works and keeps starting. Nothing is broken.
  1. Keep your existing backup folder and **don't make a new backup**: the box now has Linux in its
     spare boot slot, so a new backup would not be a copy of stock Android.
  2. Set up Android again if it asks, re-enable USB debugging and root (after a factory reset,
     Magisk must be installed again; `rootshell2.jar` works from the installer folder).
  3. Optional, to help: run the installer with **4) Collect diagnostics** and open an issue with
     the `diagnostics-<date>.txt` and `install-log-<date>.txt` files.
  4. To install again: run the installer with **3) Return to stock Android** and your
     **original** backup, let Android start, enable USB debugging and root again, then run
     **1) Install Linux** with the same backup. This time leave the box powered until the
     installer prints `INSTALLATION COMPLETE` (up to about 25 minutes).
- **Every start ends in the rescue system** (the TV shows `jmsc200a-rescue login:`, the box answers
  as `jmsc200a-rescue.local`): usually the box lost power during the first start, while the TV
  showed only the boot logo. Linux was not completely unpacked; Android's user data is already
  erased. The installation can be finished from the rescue system without a new backup:
  1. Leave the box on, connected to your router by Ethernet.
  2. On the PC, in the installer folder (Windows: PowerShell; Linux: a terminal; the password is
     the one you chose in the installer):
     ```
     scp box/rescue-retry-first-start.sh root@jmsc200a-rescue.local:/root/
     ssh root@jmsc200a-rescue.local sh /root/rescue-retry-first-start.sh
     ```
     (Without a network: copy the file to a USB stick, log in on the TV as `root` with a USB
     keyboard, `mount /dev/sda1 /mnt` and run `sh /mnt/rescue-retry-first-start.sh`.)
     This only shows the state and changes nothing. It says `RETRY POSSIBLE` only if stage 2
     finished, Linux has never run on this box, there is no complete Linux on userdata and the
     Debian copy on `cache` is intact; otherwise it explains why not (send that output with an
     issue).
  3. If it says `RETRY POSSIBLE`: log in (`ssh root@jmsc200a-rescue.local` or on the TV) and run
     `sh /root/rescue-retry-first-start.sh retry`, then type `RETRY`. The box restarts and unpacks
     Debian again: the TV shows only the boot logo for about 5 (server image) to 15 (Desktop image)
     minutes. **Don't unplug it.** Then log in as after a normal installation.

## D. Android starts instead of Linux

This is the last fallback: Linux, the fallback kernel and the rescue system all failed to start (or
`jmsc200a-boot android` was used). When Android starts, it finds Linux's file system in its
user-data partition and **formats it, like a factory reset: Linux and your files are erased.**
Android then works normally.

To find out what happened, re-enable USB debugging and run the installer with
**4) Collect diagnostics**. To use Linux again, run the installation again.

## E. Nothing starts

If the TV stays dark and neither Linux, the rescue system nor Android answer after 5 power-cycles:

1. Try once more with a different power outlet and HDMI cable, and wait 5 minutes.
2. Holding the box's pinhole button while plugging in the power should start Android recovery.
   **This has not been verified on the JMSC200A.** In Android recovery: *Reboot system now*.
3. If that does not help, open an issue with what the TV and the front LED show. Do not try unbrick
   tools for other boxes: they write the bootloader and can make things worse.

## Returning to stock Android

This returns the box to how it was **before the installation** (still unlocked and rooted), and
erases Linux and all its files. Copy off anything you want to keep first.

Run the installer and choose **3) Return to stock Android**:
1. Choose the backup folder from your installation. It is checked file by file first.
2. Tell the installer where the box is:
   - **in Linux**: it copies the backup images and checksum list over SSH and runs the restore
     there (enter your Linux password when asked);
   - **in Android** (adb works): it does the same over adb.
3. Type `I ACCEPT THE RISK`.

The restore checks the backup serial and slot against the box. It writes back the original
boot settings (`env`) and the inactive boot partition only, reads both back to verify
them, and leaves Android recovery the command to wipe user data and cache. The box restarts, Android
recovery wipes Linux and the rescue system, and Android starts as after a factory reset.

By hand, from Linux, with `env.img`, `boot_a.img`, `boot_b.img`, `misc.img` and `SHA256SUMS` copied to a folder:
`sudo jmsc200a-restore-stock <folder> --factory-reset`, then `sudo reboot`.
