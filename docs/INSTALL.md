# Installing Linux on the JMSC200A

> [!WARNING]
> **Flash at your own risk.** This can brick your box. The author is **not responsible** for any
> bricked device or other loss; there is **no warranty**. Use only a box you own and can afford to
> lose. Tested on the author's own JMSC200A units only. Full warning: [README](../README.md).

Read this page once completely before you start. Keep [RECOVERY.md](RECOVERY.md) at hand.

## What the installation does, in plain words

- Android stays on the box, unmodified, as the last fallback.
- Android's **user data (apps, logins, files in Android) is erased**: Linux lives in that space.
- Nothing that starts the box (bootloader, secure firmware, calibration data) is ever written.
- The installer verifies a partition backup on your PC **excluding Android user data**.
  Save your personal files separately first.
- The installer stages temporary files in Android. It waits for `I ACCEPT THE RISK`
  before flashing partitions.

## What you need

| | |
|---|---|
| Box | Jio **JMSC200A**, already **unlocked and rooted** (adb as root, or `su`), active slot `_a` or `_b` |
| PC | Windows 10/11 or Linux, about 10 GB free disk space |
| Cable | USB cable from the PC to the box's USB port (or the box on your network, see step 2) |
| Network | Ethernet cable from the box to your router |
| Power | the box's own power adapter. **Don't unplug the box during the installation** |
| Time | 30-60 minutes |

## Step 1: download

From [Releases](https://github.com/themayankraut/linux-amlogic-sc2-images/releases), download
the installer ZIP and its `.zip.sha256` file into the same folder. Skip GitHub's **Source code**
archives: they do not include Debian.

**Debian 13 ARM64 is already inside `images/rescue.img` in the ZIP.** Rescue prepares the
Linux filesystem; on the next boot the installer unpacks Debian and its kernel modules
from the box's cache. No Debian mirror or ISO is needed during installation. Do not
extract or flash the individual images yourself.

Verify the download in that folder (replace the version below for other releases):

**Windows PowerShell**

```powershell
$zip = 'jmsc200a-linux-0.1.0-beta2.zip'
$expected = ((Get-Content "$zip.sha256" -Raw) -split '\s+')[0]
if ((Get-FileHash $zip -Algorithm SHA256).Hash -ne $expected) { throw 'ZIP checksum mismatch' }
```

**Linux**

```sh
sha256sum -c jmsc200a-linux-0.1.0-beta2.zip.sha256
```

Stop if verification fails. Unpack the **whole** ZIP into a short path, e.g. `C:\jmsc200a`
(Windows) or `~/jmsc200a` (Linux). The installer also checks the extracted files against
`SHA256SUMS`. Keep the folder and your backup for recovery.

## Step 2: allow the PC to talk to the box

In Android on the box:
1. *Settings > Device Preferences > About*: select *Build* 7 times ("You are now a developer").
2. *Settings > Device Preferences > Developer options*: turn on *USB debugging*.
3. Connect the USB cable. When the TV asks "Allow USB debugging?", tick *Always allow from this
   computer* and choose *OK*.

Without a USB cable: turn on network debugging instead and type the box's IP address when the
installer asks for it.

## Step 3: start the installer

- **Windows:** double-click `install.bat`. If Windows SmartScreen warns, choose *More info > Run
  anyway* (the scripts are plain text, you can read them).
- **Linux:** open a terminal in the folder and run `./install.sh` (needs `adb`:
  `sudo apt install adb`).

Choose **1) Install Linux**. The installer then goes through these steps on its own and tells you
what it does. A log file `install-log-<date>.txt` is written in the folder.

Check the **active slot** and **Linux target** printed by the installer:

| Android active | Linux target | Hardware coverage |
|---|---|---|
| `_a` | `boot_b` | Offline tests only |
| `_b` | `boot_a` | Automatic selection tested through Debian login on V06 (Windows installer) |

There is no slot switch to perform. If Android and the boot settings disagree,
the installer stops. After an Android update, make a new backup rather than
reusing one from a different slot or build.

| Step | What happens | Changes the box? |
|---|---|---|
| Checking the downloaded files | every file against `SHA256SUMS` | no |
| adb | if `adb` is missing (Windows), offers to download Google's platform tools | no |
| Connecting / root access | finds the box, checks it's a JMSC200A and that root works | no |
| Checking the box | model, unlock state, active slot, Linux target, partition sizes, boot settings, free space; one PASS/WARN/FAIL line each | no |
| Backup | copies every partition except Android's user data (about 4 GB) to `backups\backup-<serial>-<date>`, then checks every file on the PC | no |
| Your Linux account | user name, password, optional SSH key from this PC | no |
| Confirmation | shows the warning again; you type `I ACCEPT THE RISK` | - |
| Stage 1 (Android) | copies Linux to the box, writes the inactive boot partition and `cache`, adds the Linux boot chain to the boot settings, verifies everything, restarts the box | **yes** |
| Stage 2 (rescue system) | runs by itself: erases Android's user data and creates the Linux file system there, restarts | **yes** |
| First start | unpacks Debian, creates your account, starts Linux | **yes** |

**If a check says FAIL:** stop. The message tells you why. Nothing has been changed.

**Keep the backup folder** and copy it somewhere else too (USB stick, cloud). It is your way back to
stock Android.

## Step 4: wait

After stage 1 the box restarts several times. The TV may stay black or show scrolling text for a
while. It takes 5-20 minutes. **Don't unplug the box.**

The installer looks for the box on your network as `jmsc200a.local`. When Linux is up it prints
`INSTALLATION COMPLETE` and how to log in. When Linux has started, the TV shows a login screen with
the box's IP address; you can type that address into the installer window too.

If Android starts again instead, the installation did not finish. The installer collects the box's
logs into a `diagnostics-<date>.txt` file; see [RECOVERY.md](RECOVERY.md).

## Step 5: log in

```
ssh <your user>@jmsc200a.local
```

(or `ssh <your user>@<IP address>`), or log in on the TV with a USB keyboard. Your user can use
`sudo` with the same password.

First things to do:
- Wi-Fi: `sudo nmtui` > *Activate a connection*.
- Updates: `sudo apt update && sudo apt upgrade` (a snapshot is taken automatically first).
- Change the host name if you have more than one box: `sudo hostnamectl hostname <name>`.

## After the installation

- Updates, snapshots, rollback: [UPDATES.md](UPDATES.md).
- Keep the backup folder.
- Back to Android: run the installer again and choose **3) Return to stock Android**
  ([RECOVERY.md](RECOVERY.md)).
