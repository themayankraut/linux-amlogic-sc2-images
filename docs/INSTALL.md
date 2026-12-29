# Installing Linux on the JMSC200A

> [!WARNING]
> **Flash at your own risk.** This can brick your box. The author is **not responsible** for any
> bricked device or other loss; there is **no warranty**. Use only a box you own and can afford to
> lose. Tested on the author's own JMSC200A units only. Full warning: [README](../README.md).

Read this page once completely before you start. Keep [RECOVERY.md](RECOVERY.md) at hand.

> [!IMPORTANT]
> **Beta3 is a fresh install.** If your box runs beta1 or beta2, copy your files off it, return
> it to stock Android with your old installer and backup, and get root access in Android again
> before you follow this page; see [Beta2 to beta3](UPDATES.md#beta2-to-beta3). The
> installation erases Android's user data, which is where Linux lives.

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
| Box | Jio **JMSC200A** (no other JMS model), already **unlocked** with **root access** (see below), active slot `_a` or `_b` |
| PC | Windows 10/11 or Linux, about 10 GB free disk space |
| Cable | USB A-to-A cable from the PC to the box's **black** USB port (or the box on your network, see step 2). A data-only cable without the 5 V wire is safest ([USB.md](USB.md#cable-and-power)) |
| Network | Ethernet cable from the box to your router |
| Power | the box's own power adapter. **Don't unplug the box during the installation** |
| Time | 30-60 minutes |

## Root access

The installer needs administrative (root) access on the box to write partitions and boot
settings. **Getting root is up to you**: set it up before running the installer; this project
does not cover how. The installer detects the method by itself, in this order:

1. **adb as root:** if `adb shell` already runs as root on your box, nothing else is needed.
2. **Option A: rootshell2.jar.** Either place `rootshell2.jar` in the installer folder (next
   to `install.sh` / `install.bat`), or push it to the box beforehand
   (`adb push rootshell2.jar /data/local/tmp/`). The installer checks both locations
   automatically. You can also pass `--root-jar PATH` (or `-RootJar PATH` on Windows) to
   specify a different file on the PC.
3. **Option B: Magisk.** Install Magisk on the box. When the installer runs `su`, allow root
   access when prompted on the TV.

If none of them works, the installer stops with a message explaining options A and B. Nothing
has been changed on the box at that point.

## Step 1: download

From [Releases](https://github.com/themayankraut/linux-amlogic-sc2-images/releases), download
the installer ZIP and its `.zip.sha256` file into the same folder. Beta3.1 has two ZIPs:
`jmsc200a-linux-0.1.0-beta3.1.zip` (server image) and
`jmsc200a-linux-desktop-0.1.0-beta3.1.zip` (Desktop image, see [DESKTOP.md](DESKTOP.md)). The installer and the steps are the same for both. Skip GitHub's
**Source code** archives: they do not include Debian.

**Debian 13 ARM64 is already inside `images/rescue.img` in the ZIP.** Rescue prepares the
Linux filesystem; on the next boot the installer unpacks Debian and its kernel modules
from the box's cache. No Debian mirror or ISO is needed during installation. Do not
extract or flash the individual images yourself.

Verify the download in that folder (for the Desktop ZIP or other releases, replace the file
name below):

**Windows PowerShell**

```powershell
$zip = 'jmsc200a-linux-0.1.0-beta3.1.zip'
$expected = ((Get-Content "$zip.sha256" -Raw) -split '\s+')[0]
if ((Get-FileHash $zip -Algorithm SHA256).Hash -ne $expected) { throw 'ZIP checksum mismatch' }
```

**Linux**

```sh
sha256sum -c jmsc200a-linux-0.1.0-beta3.1.zip.sha256
```

Stop if verification fails. Unpack the **whole** ZIP into a short path, e.g. `C:\jmsc200a`
(Windows) or `~/jmsc200a` (Linux). The installer also checks the extracted files against
`SHA256SUMS`. Keep the folder and your backup for recovery.

## Step 2: allow the PC to talk to the box

In Android on the box:
1. *Settings > Device Preferences > About*: select *Build* 7 times ("You are now a developer").
2. *Settings > Device Preferences > Developer options*: turn on *USB debugging*.
3. Connect the USB cable to the box's black port. When the TV asks "Allow USB debugging?", tick
   *Always allow from this computer* and choose *OK*.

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
| Checking the box | model, unlock state, active slot, Linux target, partition sizes, boot settings, Wi-Fi chip (RTL8822ES or RTL8822CS: PASS; another chip: WARN, no Wi-Fi), free space; one PASS/WARN/FAIL line each. INFO lines name the eMMC (model, manufacturer, firmware, date), also in the diagnostics: please include them in bug reports | no |
| Backup | copies every partition except Android's user data (about 4 GB, 5-15 minutes) to `backups\backup-<serial>-<date>`, then checks every file on the PC. Nothing is written to the box before this backup is complete | no |
| Your Linux account | user name, password, optional SSH key from this PC | no |
| Confirmation | shows the warning again; you type `I ACCEPT THE RISK` | - |
| Stage 1 (Android) | copies Linux to the box, writes the inactive boot partition and `cache`, adds the Linux boot chain to the boot settings, verifies everything, restarts the box | **yes** |
| Stage 2 (rescue system) | runs by itself (under a minute): erases Android's user data and creates the Linux file system there, restarts | **yes** |
| First start | unpacks Debian (about 15 minutes for the Desktop image, 5 for the server image; **the TV shows only the boot logo**), creates your account, starts Linux | **yes** |

**If a check says FAIL:** stop. The message tells you why. Nothing has been changed.

**Keep the backup folder** and copy it somewhere else too (USB stick, cloud). It is your way back to
stock Android.

## Step 4: wait

After stage 1 the box restarts several times and installs Linux by itself; you don't have to do
anything on the box. **Don't unplug the box, even if the TV shows only the boot logo for a long
time.** This is what you will see:

| Phase | Takes about | The TV shows |
|---|---|---|
| Stage 2 (rescue system) | under a minute | the boot logo (maybe briefly a text login of the rescue system: don't log in) |
| First start: Debian is unpacked | **about 15 minutes** (Desktop image), **about 5 minutes** (server image) | **only the boot logo, with no text and no progress** |
| Linux starts | 1-2 minutes | a text login (server image) or the desktop (Desktop image) |

In total up to about 25 minutes. While it waits, the installer on the PC prints every minute what
it sees and how long it has been waiting. It waits up to 45 minutes.

If the box loses power during the installation, the installation does not finish: Android starts
again, or every start ends in the rescue system. Nothing is broken; see
[RECOVERY.md, case C](RECOVERY.md#c-the-installation-did-not-finish).

The installer looks for the box on your network as `jmsc200a.local`. When Linux is up it prints
`INSTALLATION COMPLETE` and how to log in. With the server image the TV then shows a text login
with the box's IP address; you can type that address into the installer window too. The Desktop
image starts its desktop on the TV instead.

If the installer prints `STOPPED`, or Android starts again instead of Linux, the installation did
not finish. The installer collects the box's logs into a `diagnostics-<date>.txt` file; see
[RECOVERY.md, case C](RECOVERY.md#c-the-installation-did-not-finish).

## Step 5: log in

```
ssh <your user>@jmsc200a.local
```

(or `ssh <your user>@<IP address>`), or log in on the TV with a USB keyboard. Use the user name
and password you chose in the installer (or the SSH key, if you added one). Your user can use
`sudo` with the same password. The Desktop image logs this user in on the TV automatically
(you can turn that off, see [DESKTOP.md](DESKTOP.md)).

First things to do:
- Wi-Fi: `sudo nmtui` > *Activate a connection*.
- Updates: `sudo apt update && sudo apt upgrade` (a snapshot is taken automatically first).
- Change the host name if you have more than one box: `sudo hostnamectl hostname <name>`.

## After the installation

- Updates, snapshots, rollback: [UPDATES.md](UPDATES.md).
- Extra kernel parameters: `sudo jmsc200a-kernel args` ([RECOVERY.md](RECOVERY.md#kernel-parameters)).
- Keep the backup folder.
- Back to Android: run the installer again and choose **3) Return to stock Android**
  ([RECOVERY.md](RECOVERY.md)).

## Optional: 2.1 GHz CPU boost

The CPU's top speed is 2.0 GHz (2004 MHz). Beta3 also has a 2.1 GHz step, which is **off by
default**: the kernel only uses it after you turn on the CPU boost. It runs the CPU at the highest
voltage the board can supply (1049 mV) and gives up to about 5 % more speed under full load. On
the author's box the firmware accepted this speed, and it passed a 20-minute stress test, a
30-minute soak and a voltage margin test.

Turn it on, now and at every start:

```
echo 'w- /sys/devices/system/cpu/cpufreq/boost - - - - 1' | sudo tee /etc/tmpfiles.d/jmsc200a-boost.conf
sudo systemd-tmpfiles --create /etc/tmpfiles.d/jmsc200a-boost.conf
```

To check: `cat /sys/devices/system/cpu/cpufreq/boost` shows `1`, and
`cat /sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq` shows `2100000`.

Turn it off: delete the file and restart the box.

```
sudo rm /etc/tmpfiles.d/jmsc200a-boost.conf
sudo reboot
```

Writing `0` to `/sys/devices/system/cpu/cpufreq/boost` is not enough on its own: the kernel keeps
allowing 2.1 GHz until the next start.
