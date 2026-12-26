# Recovery: when something goes wrong

First: **don't panic, and don't write anything to the box by hand.** Power-cycling the box moves on
to the next fallback by itself.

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
   `/var/log/jmsc200a-trial.log` on the rescue system.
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

## C. The installation did not finish

Android came back during the installation, or the installer printed STOPPED.

- **STOPPED before "Stage 1"**: nothing was changed. Fix what the message says and run the installer
  again.
- **STOPPED in stage 1**: the box was not restarted. Stage 1 writes only the inactive boot partition
  and `cache`, and changes the boot settings only as its very last step after all checks. Run the
  installer again; it continues with your existing backup.
- **Android came back after stage 1**: Android's user data was erased (by stage 2 or by Android
  itself); set up Android again if it asks, re-enable USB debugging, and run the installer with
  **4) Collect diagnostics**. Open an issue with the `diagnostics-<date>.txt` file. You can run the
  installation again, or return to stock (below).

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
