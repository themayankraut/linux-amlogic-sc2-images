Debian Linux for the Jio JMSC200A - release @VERSION@
=====================================================

Unofficial, Debian-based. Not affiliated with Jio, Amlogic, Realtek or Debian.

FLASH AT YOUR OWN RISK. Installing changes the software on the box's internal
storage and can leave it unable to start. The author is not responsible for
any damage or loss; there is no warranty (LICENSE.txt, sections 11 and 12).
Use only a box you own and can afford to lose. Installing ERASES Android's
user data (apps, logins, files in Android).

Debian 13 (trixie) ARM64 is included in images/rescue.img. The installer
unpacks it automatically. No Debian ISO or separate OS download is needed.
Do not flash individual images. Save Android files separately before starting:
the verified partition backup excludes Android user data.

What you need
-------------
- A Jio JMSC200A that is already unlocked, with root access set up
  (not covered here): adb as root, rootshell2.jar (in the installer folder
  or already pushed to /data/local/tmp/ on the box; not included), or
  Magisk installed on the box. The installer detects which is available.
  Only active _b has been tested on hardware.
- A Windows 10/11 or Linux PC, a USB A-to-A cable for the box's black port
  (data-only, without the 5 V wire, is safest; or the box on your network),
  about 10 GB free disk space on the PC.
- Windows can download adb if missing. On Debian/Ubuntu: sudo apt install adb
- An Ethernet cable from the box to your router (recommended).
- 30-60 minutes. Do not unplug the box while it installs.

How to install
--------------
1. Unpack this whole zip into a folder with a short path, e.g. C:\jmsc200a
2. On the box (Android): Settings > Device Preferences > About: tap "Build"
   7 times. Then Developer options: turn on USB debugging. Connect the USB
   cable to the box's black port.
3. Windows: double-click install.bat
   Linux:   ./install.sh
4. Choose "1) Install Linux" and follow the instructions. The installer:
   - checks the downloaded files and the box (nothing is changed),
   - makes and verifies a backup in "backups" (about 4 GB, 5-15 minutes;
     keep it!),
   - asks for your Linux user name and password,
   - asks you to type I ACCEPT THE RISK,
   - installs and waits until Linux has started. The box restarts and
     installs Linux by itself (up to about 25 minutes). For about 15
     minutes (Desktop image; about 5 for the server image) the TV shows
     ONLY the boot logo, with no text and no progress: this is normal.
     Do NOT unplug the box (docs/INSTALL.md, step 4).
5. Log in with the user name and password you chose:
   ssh <user>@jmsc200a.local  (or the IP address shown on the TV),
   or with a USB keyboard on the TV. The Desktop image logs in on the TV
   by itself. Wi-Fi: sudo nmtui

Coming from beta2: beta3 is a fresh installation. Return the box to stock
Android with your old installer and backup first (docs/UPDATES.md).

Back to Android: run the installer again and choose "3) Return to stock Android".
Problems: open docs/RECOVERY.md in this folder, or use option 4 (diagnostics).

Documentation and source code:
  https://github.com/themayankraut/linux-amlogic-sc2-images
Kernel source: https://github.com/themayankraut/linux-amlogic-sc2
