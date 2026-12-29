# Changelog

## 0.1.0-beta3.1 (pre-release, 2026-12-29)

A small update of beta3. Linux `7.3.9-jmsc200a-b3` (same release name as beta3), branch
`sc2-v7.3.9` of linux-amlogic-sc2, commit `c66b5d0eccc46e9e321151681b1129d48cda3894`, tag
`sc2-v7.3.9-v6.1`: 4 kernel commits on beta3's `f071cbe4f1da` (eMMC only; 3 files changed,
745 lines added, 41 removed).

| Download | Size |
|---|---|
| `jmsc200a-linux-0.1.0-beta3.1.zip` (server) | 296 MiB |
| `jmsc200a-linux-desktop-0.1.0-beta3.1.zip` (Desktop) | 875 MiB |
| `jmsc200a-linux-update-0.1.0-beta3.1.tar.gz` (update for beta3 installations, server and Desktop) | 28 MiB |

The SHA-256 of each download is in the `.sha256` file next to it and in the release notes.

**Which one?**

- **Installed with beta3** (server or Desktop): update with
  `jmsc200a-linux-update-0.1.0-beta3.1.tar.gz`, see
  [docs/UPDATES.md](docs/UPDATES.md#beta3-to-beta31). Your files and settings stay. The box
  needs Internet during the update.
- **Installed with beta2, or new:** install with one of the ZIPs, as for beta3 (beta2 to
  beta3.1 is a fresh installation, see [docs/UPDATES.md](docs/UPDATES.md#beta2-to-beta3)).
- **Your beta3 installation hung at the first start** (Samsung BJTD4R eMMC): install
  beta3.1 with the installer.

The marks are the same as for beta3 (below); *tested by a user* means a tester saw it on their
own box, not on the author's. **Not yet tested:** a fresh installation of beta3.1 on a box
(*pending*). The images passed the build's checks; the installer changed only in the
RTL8822CS and eMMC lines below.

- **eMMC: HS400 is tuned for each box, with HS200 as the safe fallback.** Beta3 ran HS400
  with fixed timing values that came from one box; some boxes with a Samsung BJTD4R 32 GB eMMC
  hung at their first start. The kernel now tunes HS400 for the eMMC it finds at every start,
  like Amlogic's own driver: it sweeps the command delay and the data strobe and takes the
  middle of the passing range, then checks the result strictly against data it read before in
  HS200 (reads only; nothing is written). If the tuning or the check fails, or the eMMC reports
  an error in HS400 later, the eMMC is brought up again in HS200 for that boot. A request the
  eMMC controller never finishes now ends with a time-out (the hardware time-out plus one
  second) instead of blocking the system forever. The kernel log shows what happened:
  `HS400 tuned: command delay ... strobe shift ...` or `HS400 tuning failed, using HS200`
  (`sudo dmesg | grep HS400`). To keep the eMMC in HS200 anyway:
  `sudo jmsc200a-kernel args add meson_gx_mmc.no_hs400=1` (see kernel parameters below).
  *Tested on the box* on two boxes with different eMMCs: A31M8C (command delay 42 in the
  passing range 23-60, strobe 21 in 6-35) and D04D00 (command delay 46 in 29-62, strobe 17 in
  2-32, which is beta3's fixed value). On both, data read in HS400 was identical to HS200, reads
  ran at about 185-194 MB/s, written data verified (4 GiB on one box), filesystem scrub and a
  read soak without errors. A test kernel that moves the tuned strobe out of its range made both
  boxes fall back to HS200 by themselves, without hanging and with intact data. The BJTD4R
  eMMC itself: *needs testers* (no such box here; not yet confirmed by a user).
- **Update from beta3 without reinstalling:** `jmsc200a-linux-update-0.1.0-beta3.1.tar.gz`
  (one bundle for server and Desktop) updates a beta3 installation: `firmware-realtek` from
  Debian (needs Internet), this release's tools for the rescue system and then the main system
  (previous versions kept), and the kernel and device tree as a trial. The boot settings are
  not changed; `sudo ./update.sh --check` shows the plan without changing anything. The kernel
  keeps its release name, so the update first checks that its modules are the same code as the
  installed ones (they are for boxes installed from the published beta3 ZIPs). See
  [docs/UPDATES.md](docs/UPDATES.md#beta3-to-beta31). *Tested on the box*: a Desktop box
  installed with beta3 (check, update, restart, a second run with nothing to do). A box whose
  rescue system still had one kernel module from a pre-release build was refused before any
  change, as intended. Also checked offline (a simulated beta3 installation: refusals, failures,
  restoring the rescue system's tools).
- **Extra kernel parameters for the main system:** `sudo jmsc200a-kernel args add PARAM` (also
  `show`, `set`, `remove`, `clear`), for example `meson_gx_mmc.no_hs400=1`. The rescue system
  never uses them, and new parameters are on trial like a kernel update: if Linux does not start
  completely with them, the rescue system restores the previous ones and restarts Linux. Only
  plain parameters are accepted (letters, digits, `_ . , : = + / @ -`); parameters the boot chain
  or the recovery depends on (`root`, `init`, `console`, `panic`, ...) are refused. Boxes
  installed with beta3 need the beta3.1 update (it updates the rescue system, which undoes
  failed parameters), then `sudo jmsc200a-kernel args enable` once (updates one boot setting,
  checked); a fresh installation has both. Parameters are changed only when the rescue system
  can undo them. The installer's diagnostics show the parameters. See
  [docs/RECOVERY.md](docs/RECOVERY.md#kernel-parameters). *Tested on the box* (on the updated
  box): `args enable`, then `meson_gx_mmc.no_hs400=1` ran the eMMC in HS200; a parameter that
  stops every start was undone by the rescue system by itself, which restored the previous
  parameters; `args clear` brought HS400 back. The boot chain was also checked offline in a
  sandbox U-Boot with the same shell.
- **Boxes with an RTL8822CS Wi-Fi/Bluetooth chip** (SDIO `024c:c822`, some units instead of
  the RTL8822ES): Wi-Fi and Bluetooth work. Both images include Debian's `firmware-realtek`
  (about 20 MB installed), which has this chip's firmware; the installer's box check shows
  PASS for it and no longer copies RTL8822ES firmware from Android on these boxes. See
  [docs/FIRMWARE.md](docs/FIRMWARE.md). *Tested by a user* on beta2 with `firmware-realtek`
  installed by hand: Wi-Fi connected, Bluetooth scan worked. With the beta3.1 images: *needs
  testers*. On a box with the RTL8822ES, `firmware-realtek` changes nothing (its Bluetooth
  still loads the firmware from the box): *tested on the box*. On a box installed with beta3
  the beta3.1 update installs it.
- **eMMC model and firmware in every report:** the installer's box check (options 1 and 2), its
  diagnostics (option 4) and the rescue system's logs print the eMMC's name, manufacturer and
  OEM ID, revisions, firmware version and date (for example `name: BJTD4R`,
  `manfid: 0x000015`). On an installed system: `jmsc200a-emmc-id`. Read-only.
  `jmsc200a-emmc-id` *tested on the box* (after the update); the installer's lines are checked
  offline (simulated sysfs) and *pending* on a box.

Everything else is as in beta3, including its limits: VP9 and AV1 are decoded in software (see
[Video playback](#video-playback)), and the [known limitations](#known-limitations), for
example the logo-only first start of the installation.

Claude Opus (Anthropic) assisted with the kernel changes, the tests and the
release preparation.

## 0.1.0-beta3 (pre-release, 2026-12-26)

Linux `7.3.9-jmsc200a-b3`, branch `sc2-v7.3.9` of linux-amlogic-sc2, commit
`f071cbe4f1da17ab1bae30f50fef293fdc812ab3`. 167 kernel commits since beta2 (tag
`sc2-v7.3.9-v5.3`): 104 files changed, 23,414 lines added.

| Download | Size |
|---|---|
| `jmsc200a-linux-0.1.0-beta3.zip` (server) | 287 MiB |
| `jmsc200a-linux-desktop-0.1.0-beta3.zip` (Desktop) | 865 MiB |

The SHA-256 of each download is in the `.sha256` file next to it and in the
release notes (a checksum cannot be written into the file it checks).

**For the Jio JMSC200A only.** Do not install it on other JMS models (see the
README warning).

**Two downloads of the same beta3.** The **server image**
(`jmsc200a-linux-0.1.0-beta3.zip`) is Debian without a desktop, used over
SSH or the text console. The **Desktop image**
(`jmsc200a-linux-desktop-0.1.0-beta3.zip`) adds a desktop for the TV (see
[Desktop image](#desktop-image-second-download) below). Both have the same
kernel, installer and rescue system; download the one you want.

**Testers wanted.** This is a beta. We skipped the planned 2-hour combined
stress run before release: people who install beta3 are the testers. Most
features below were tested on the author's box; the ones marked *pending*
or *needs testers* were not, and may not work. Please report what you see.

**Coming from beta2?** Do a fresh installation: copy your files off, return
the box to stock Android with your old backup, then install beta3. The beta2
update tool cannot replace the device tree that the bootloader loads, and
beta3 needs a new one. The installer needs root access in Android again;
getting it is up to you. See
[docs/UPDATES.md](docs/UPDATES.md#beta2-to-beta3).

How to read the marks:

- *Tested on the box*: seen or measured on the author's JMSC200A.
- *Tested with a simulated screen/receiver*: the box was checked with a
  made-up TV or receiver description (EDID). The box sends the right
  signals, but no real TV or receiver has confirmed it.
- *Needs testers*: we don't have the hardware to prove it.
- *Pending*: built, but not yet run on the box, or still being tested.
  Treat it as unknown.

### Speed

- **Faster CPU:** up to 2.0 GHz (was 1.5 GHz), with the voltage table of the
  stock firmware for this chip. 10-minute full-load run at 2004 MHz, peak
  55.6 °C. *Tested on the box.*
- **13 CPU steps from 100 to 2004 MHz, new ones at 1.2 and 1.4 GHz, and a
  CPU cluster bus (DSU) that scales with the CPU:** like the stock firmware.
  A new CPU frequency driver picks the voltages for the chip's speed bin
  (bins 2 and 3), and if a clock change fails the CPU falls back to a safe
  speed. Every step ran 60 s of checksummed full load; 1847 speed changes,
  all correct. *Tested on the box.*
- **Optional 2.1 GHz boost:** off by default, so the top speed stays 2.0 GHz.
  One command turns it on, see
  [docs/INSTALL.md](docs/INSTALL.md#optional-21-ghz-cpu-boost). The firmware
  accepts the speed; 20-minute stress test (2902 checks), 30-minute soak
  (8714 checks, peak 65.6 °C) and voltage margin test passed (stable at
  1020.2 mV, 28 mV below the step's 1049 mV). Turning it off again needs a
  restart (delete the file, then reboot). *Tested on the box.*
- **Calmer CPU frequency handling:** the governor changes the speed at most
  every 20 ms (`/etc/tmpfiles.d/jmsc200a-cpufreq.conf`). Faster eMMC reads
  and far fewer speed changes. *Tested on the box.*
- **Faster storage:** the internal eMMC runs in HS400 mode, like Android.
  Reads measured at about 150-188 MB/s depending on the test (was about
  120 MB/s). *Tested on the box.*
- **GPU:** Mesa from Debian trixie-backports (26.x); the Mesa 25.0.7 in
  Debian 13 hangs this GPU. The GPU also uses the stock firmware's top step,
  846 MHz. This step comes from a separate clock generator (the GP0 PLL),
  which the kernel now starts the way Amlogic's own kernel does and keeps
  running. Without that fix the GPU lost its clock when it slowed down
  after drawing, and the box froze a few seconds after the desktop went
  idle (found on a second box during release testing). With the fix:
  300 busy/idle cycles at up to 846 MHz on that box and 150 on the
  author's first box without a single error, plus 150 cycles together with
  full load on all four CPU cores. *Tested on the box* (two boxes). The
  800 MHz step now really runs at 800 MHz (before, a 1 Hz rounding detail
  in the device tree made it run slower); measured 799.9 MHz, and 150 and
  139 busy/idle cycles with 800 MHz as the top step on the two boxes without an
  error. *Tested on the box.*

### Video playback

- **Hardware video decoding:** H.264, HEVC (8 and 10 bit), VP9 (profile 0
  and 2), AV1, MPEG-2 and MJPEG run on the video decoder, not the CPU
  (`/dev/video0`). Pictures compared with software decoding. Decoding alone
  is fast enough for 4K with HEVC, VP9 and AV1. *Tested on the box* (test
  clips, GStreamer).
- **4K H.264 at full speed:** the decoder now works on its own queue, so the
  player can prepare the next picture while the current one is decoded.
  4K30 H.264 plays steadily at 29.97 fps with no dropped frames in our test
  player (frames straight to the screen); FFmpeg (v4l2-request)
  decodes up to 34.7 fps. Pictures are bit-exact with software decoding on
  all test clips. *Tested on the box.*
- **Video straight to the screen (zero-copy):** decoded frames go to a video
  plane without a copy through the CPU. 720p and 1080p play at full frame
  rate in our test player; 4K60 HEVC plays at 59.9 fps with no dropped
  frames, both with 1080p output and at native 4K. *Tested on the box.* Kodi
  uses the same V4L2 decoder and shows the frames through the GPU (see the
  Desktop image section); mpv and Firefox use VA-API (next items). Firefox
  itself on the box: H.264 in hardware on the author's screen with an
  earlier build (a local test page); YouTube in Firefox (H.264 through the
  new setting) was not re-tested on the box for this build.
- **VA-API (mpv, Firefox):** H.264 and 8-bit HEVC are decoded in hardware
  through VA-API, bit-exact against software decoding. *Tested on the box*
  (test clips). VP9 is decoded in software in beta3 (see the Desktop image
  section). Before, the VA-API driver refused HEVC on this
  decoder and mpv and Firefox fell back to software. In mpv on the author's
  screen, the 8-bit test videos played with hardware decoding. *Tested on
  the box.*
- **10-bit HEVC and VP9 in mpv and Firefox:** decoded in software (the
  decoder writes 10-bit video as 8-bit pictures, so the VA-API driver turns
  it down and the players switch by themselves). This may stutter, above
  all at 4K. *Tested on the box* (mpv switches to software; a 10-bit HEVC
  video stuttered on the author's screen).
- **AV1 in software:** AV1 is decoded in software in every player on the
  Desktop image (mpv, Firefox, Kodi, GStreamer players); on YouTube Firefox
  gets H.264, which plays in hardware. AV1 hardware decoding returns
  once the decoder handles errors safely (beta4). Checked on the box:
  VA-API and GStreamer offer no AV1 hardware decoder and Firefox has AV1
  off. Playing an AV1 video: *Pending*.
- **GStreamer fix:** Debian 13's GStreamer 1.26.2 copied every 1080p HEVC
  frame through the CPU. The images include the upstream fix (from 1.26.5).
- **Decoder firmware from your own box:** the decoder needs Amlogic
  microcode and a small secure-world helper. Linux copies both from the
  box's own Android vendor partition (read-only). Nothing non-free is
  shipped. See [docs/FIRMWARE.md](docs/FIRMWARE.md#video-decoder). The
  copies match Android's files byte for byte; the secure firmware (OP-TEE)
  and the decoder start, and VA-API (`vainfo`) lists all decoder profiles.
  *Tested on the box.*
- **MPEG-4 Part 2 (DivX, Xvid)** stays on the CPU (see Known limitations).

### Display

- **4K and 4096x2160:** 3840x2160 and 4096x2160 up to 60 Hz; 4K60 in YUV
  4:2:0 when the TV needs it. A clock bug that stopped 4K at 50/60 Hz is
  fixed. *Tested with a simulated screen* (4K output and clocks checked on
  the box). *Needs testers* with a real 4K TV.
- **HDR10, HLG and 10-bit colour:** the box sends the HDR signalling and
  10-bit colour when an application asks for it; the default stays 8-bit.
  *Tested with a simulated screen. Needs testers* with a real HDR TV.
- **VRR / FreeSync:** on FreeSync monitors the refresh rate follows the
  video or game inside the monitor's range; below the range frames are shown
  two or three times. While VRR is on the CPU stays at 1 GHz or more, which
  keeps frame timing even. *Tested on the box* (timing measured with a
  monitor description). *Needs testers* with a FreeSync monitor.
- **More modes:** 1080p at 75, 100, 120 and 144 Hz and PC resolutions on
  monitors that offer them; right colours in these modes. *Tested on the box.*
- **HDMI switches and TVs waking up:** no more stuck 1024x768 console.
  *Tested on the box.*
- **Monitor showing another input at start-up:** some monitors and HDMI
  switches keep the cable "plugged" while they show another input, but only
  send their picture modes once the box's input is selected. Before, the
  desktop then stayed dark until it was restarted. Now the box treats such a
  screen as not connected until it can read its modes, checks again every
  few seconds, and the desktop or console appears by itself within about
  3 seconds of switching the monitor to the box, without logging in again.
  See [docs/DESKTOP.md](docs/DESKTOP.md). *Tested on the box* with a monitor
  shared with a PC: started with the monitor on the PC, switched it to the
  box later, and the desktop appeared by itself, still logged in.
- **Seamless boot logo:** Linux takes over the bootloader's HDMI picture
  without restarting the link, so the screen stays on from the logo to the
  console with no visible blackout; a video recording shows the HDMI signal
  never drops. No green flash and no second logo. *Tested on the box* (three
  times).

### Sound

- **HDMI audio:** on by default. 32, 44.1, 48 and 96 kHz, 16 and 24 bit.
  *Tested on the box* (heard).
- **Dolby and DTS passthrough:** AC-3, E-AC-3 and DTS, and for AV receivers
  TrueHD and DTS-HD MA (this is also how Dolby Atmos reaches a receiver).
  The box sends the right HDMI audio signalling. *Tested with a simulated
  receiver. Needs testers* with an AV receiver (does it show TrueHD, DTS-HD
  MA or Atmos?).
- **Bluetooth codecs:** LDAC, aptX, aptX HD and LC3 through PipeWire; AAC is
  an optional install (non-free, never in an image). Desktop image.
  *Needs testers* with Bluetooth headphones that support these codecs.

### Box hardware

- **Pin controller:** the box now uses the kernel's newer Amlogic A4 pin
  driver; every pin setting matches the old driver. GPIO numbers are now per
  bank (scripts with fixed GPIO numbers need updating). *Tested on the box.*
- **eMMC, Wi-Fi, Bluetooth, Ethernet:** re-tested with the new pin driver.
  *Tested on the box.*
- **Front LED:** green heartbeat while Linux starts, green steady when
  running, fast green blink during updates, red slow blink in the rescue
  system, red fast blink after a crash, red steady after a clean shutdown.
  A new service sets these states. *Tested on the box.*
- **Reset pinhole:** a short press does nothing (the LED blinks once).
  Holding it 5 s or more restarts into the rescue system, only after a
  confirmed start and never during an update. The key itself is *tested on
  the box*; short, medium (2-5 s, ignored) and long presses, the update
  block and the rescue restart were *tested on the box with a simulated
  button press*.
- **Crypto engine:** hardware AES engine (ECB/CBC) supported; slower than
  the CPU's AES instructions, so the kernel uses it only when asked for it
  by name. Also fixes a mainline bug with large requests. *Tested on the box.*
- **2D accelerator (GE2D):** colour conversion, flips and rotation in
  hardware; a mainline mix-up of flips and rotations is fixed. *Tested on
  the box.*
- **USB:** the blue port is USB 3 (host only). The black port (OTG) is now
  a normal USB host by default (before it was stuck in device mode and did
  nothing): a USB stick there is found at USB 2 speed (480 Mb/s) and its
  partitions show up. *Tested on the box.*
  `sudo jmsc200a-usb-mode device` turns the black port into a USB network
  link to a PC (box `10.55.0.1`, SSH over USB); `host` switches back. Read
  the cable warning in [docs/USB.md](docs/USB.md): the box keeps 5 V on the
  port, so use a data-only (VBUS-cut) A-to-A cable for the PC link. Device
  mode and switching back: *Tested on the box* (Windows sees a USB network
  adapter at high speed, SSH over the cable works; the box runs no DHCP: set
  `10.55.0.2/24` on the PC or use the IPv6 link-local address). USB 3 at
  5 Gb/s: *needs testers* (send `lsusb -t` with a USB 3 stick in the blue
  port; `5000M` means it works; a USB 2 stick works there at 480 Mb/s).

### Desktop image (second download)

- LXQt on Wayland (labwc) set up for a TV, automatic login (can be turned
  off), Kodi 22 as a second session, Firefox with hardware video decoding
  (its media sandbox is turned off for that; switchable), mpv, Showtime,
  PipeWire with Bluetooth audio. Brave and Widevine are optional installs.
  Guide: [docs/DESKTOP.md](docs/DESKTOP.md). The image installs and the
  desktop starts and logs in by itself: *Tested on the box* (full
  installation on a second, stock box). Video in mpv and Firefox and sound
  in the desktop programs: mpv played H.264 and 8-bit HEVC in hardware on
  the author's screen, and with this build H.264 1080p and HEVC 4K60 in
  hardware on the box (without a screen); a test tone played over HDMI.
  *Tested on the box.* Firefox played H.264 in hardware on the author's
  screen with an earlier build (a local test page); YouTube in Firefox
  (H.264 through the new setting) was not re-tested on the box for this
  build.
- `jmsc200a-browser` checks the browsers' repository keys without needing
  `gpg-agent` (before, `sudo jmsc200a-browser brave` could stop silently).
  Checked while building the image (Mozilla's key); on the box: *Pending*.
- **Kodi:** started from the menu, played H.264 1080p, HEVC 4K60 and VP9
  4K60 with hardware decoding and correct colours and a test tone over
  HDMI, and returned to the desktop by itself. *Tested on the box* (real
  monitor). Playback, including HEVC and VP9 at 4K60, looked smooth on the
  author's monitor (VP9 with the earlier build and a test clip that does not
  need backward adaptation; Kodi now decodes VP9 in software, next item).
  Kodi shows the hardware-decoded frames through the GPU (its EGL method,
  Kodi's default). The image used to select Kodi's "Direct To Plane" method
  instead, which showed every video in shades of green on this hardware
  (display driver, planned for beta4).
- **VP9 in software:** every player on the Desktop image (Firefox, mpv,
  Kodi, GStreamer players) decodes VP9 in software in beta3. The video
  decoder driver does not yet do VP9's backward probability adaptation,
  which most VP9 videos need (libvpx's default, and YouTube's), and such
  videos showed green pictures on YouTube. On YouTube, Firefox now gets
  H.264, decoded in hardware up to 1080p (no 4K on YouTube in beta3). H.264
  and HEVC files, 4K HEVC included, still play in hardware; 4K VP9 files
  may stutter. Hardware VP9 is planned for beta4. *Tested on the box*
  (without a screen): VA-API, GStreamer and Kodi's FFmpeg offer no VP9
  hardware decoder, a VP9 video made with libvpx's default settings decodes
  in software exactly like the reference, and a 4K60 VP9 file drops frames
  in software. YouTube in Firefox (H.264 through the new setting) was not
  re-tested on the box for this build.
- **Desktop programs start at full HDMI volume; the TV controls the level:**
  mpv, Firefox and the other programs that play through PipeWire started at
  40 % on the HDMI output, too quiet on a TV (found on the box). Now the
  HDMI output starts at 100 % (0 dB) at a user's first login; later changes
  are remembered. Bluetooth headphones keep PipeWire's default, and Kodi (which
  plays to HDMI directly at full level) is unchanged. *Tested on the box*:
  the HDMI output went from 40 % to 100 % at the first login, and a level
  set by the user (50 %) was kept at the next login.
- **Switching between the desktop and Kodi waits for the old session:** the
  switch now ends the old session completely before the new one starts.
  Before, switching away from a running Kodi left Kodi running in the
  background with the screen, and the new desktop stayed black. *Tested on
  the box* (real monitor): Kodi ends completely and the desktop gets the
  screen.
- **A monitor or TV switched on after the box started gets the desktop:**
  the desktop comes up in the same session when the screen is plugged in or
  switched on later, and the panel survives. If the desktop itself fails, it
  is started again in the same login instead of dropping to the login
  screen, and its messages are in the journal
  (`journalctl -t jmsc200a-desktop`). *Tested on the box* (real monitor).
- **One desktop picture:** the background at login is the same picture as
  the LXQt desktop (no switch between two wallpapers), and the desktop icons
  come back when a screen is plugged in after a start without one. *Tested
  on the box* (real monitor).
- **Start in Kodi instead of the desktop (optional):**
  `echo kodi | sudo tee /etc/jmsc200a/autologin-session` makes the box start
  Kodi at boot; leaving Kodi still goes to the desktop, and the next boot
  starts Kodi again. Back to the desktop:
  `sudo rm /etc/jmsc200a/autologin-session`. See
  [docs/DESKTOP.md](docs/DESKTOP.md#first-steps-on-the-tv). *Tested on the
  box*: with the setting the box started Kodi, leaving Kodi went to the
  desktop and the next boot started Kodi again; without it the box started
  the desktop.
- **File manager:** USB sticks appear and can be opened and safely removed;
  Computer and Trash work (gvfs and udisks2 are now in the image; before,
  Computer and Trash failed and USB sticks never appeared). The desktop shows
  Home, Trash and Computer (no Network: browsing the network would need
  Samba, which is not in the image). The internal storage (Android and system
  partitions) is hidden from the file manager. Computer, Trash and the hidden
  internal storage: *Tested on the box*; USB sticks: *Pending*.
- **Compressed swap in RAM** (zram, half of the memory) so Firefox and other
  large programs do not run out of memory on 2 GB boxes (before, Firefox with
  YouTube caused heavy memory pressure and stutter). *Tested on the box*:
  948 MiB of compressed swap (lzo-rle) is active after the start. Firefox
  with YouTube was not re-tested on the box for this build.
- Made for a TV: Kodi in the menu (*Sound & Video* > *Kodi*; leaving Kodi
  returns to the desktop without logging in); pictures open in LXImage,
  videos and music in mpv (before, the file manager opened them in
  Firefox); a taller panel; no Suspend in the menus (suspend/resume is not
  supported in beta3); no dead menu entries and key bindings; Firefox
  without its first-run pages; a UTF-8 locale; first steps (Wi-Fi,
  Bluetooth, time zone, keyboard, screen size) in
  [docs/DESKTOP.md](docs/DESKTOP.md#first-steps-on-the-tv). The optional
  AAC plugin no longer holds back Debian's PipeWire security updates.
  Settings checked on a copy of the Desktop system; on the box, the file
  types, Kodi in the menu, no Suspend, the locale and the panel height:
  *Tested on the box*.
- **No more GPU errors when a program closes:** the Desktop image ships
  Mesa 26.1.6 with the upstream fix for GPU errors and a short pause when a
  program that draws with the GPU closes (Mesa MR 44680, from Mesa 26.3).
  *Tested on the box:* 0 GPU faults in 90 test cycles (18 before). An apt
  pin keeps this build until Debian's Mesa 26.3 or newer reaches
  trixie-backports, which then replaces it on the next upgrade; a Debian
  security update for Mesa 26.1 or 26.2 would need a rebuild of ours.
  The server image has no Mesa and is not affected. mpv keeps
  `opengl-glfinish=yes` in its default settings (it was the earlier
  workaround; measured on the box without extra dropped frames, harmless).
- **Keyboard-only use:** after the last window or the menu closes, the
  keyboard goes back to the desktop icons (labwc 0.8.3 with small fixes and a
  backport from labwc 0.9.4); Super opens the menu, Super+D shows the
  desktop; see [docs/DESKTOP.md](docs/DESKTOP.md#keyboard-and-remote)
  "Keyboard and remote". *Tested on the box* (real keyboard): after Super
  and Escape the arrows move on the desktop, typing in the menu search and in
  a terminal works, Super+D and Alt+Tab work. Like Mesa, an apt pin keeps
  this labwc build until Debian ships a newer labwc (0.8.4 or later), which
  then replaces it; a Debian update of labwc 0.8.3 would need a rebuild of
  ours.
- **Panel and leaving by keyboard:** the panel no longer shows "n/a" (the
  desktop switcher, which labwc's panel backend does not support) or a Show
  desktop button that does nothing (Super+D does it); Quick Launch starts
  Firefox, Kodi, the file manager and the terminal. Ctrl+Alt+Delete opens
  the Leave dialog (shut down, reboot, log out; arrows, Enter, Escape); in
  the menu, typing `shutdown`, `reboot`, `logout` or `leave` works too, and
  these always ask first. The menu's About button works (lxqt-about added).
  *Tested on the box* (keyboard), except the About button (lxqt-about
  comes with the image).

### Installer

- **Finds the root access by itself:** adb as root, `rootshell2.jar` (in the
  installer folder, or already pushed to `/data/local/tmp/` on the box), or
  Magisk `su`, in this order; if none works it stops and explains the
  options. `rootshell2.jar` is not included. Getting root is up to you (see
  [docs/INSTALL.md](docs/INSTALL.md#root-access)). Tested offline with a
  simulated adb (19 checks). *Tested on the box:* a full installation the
  way a user does it (Desktop image) on a second, stock box, with
  `rootshell2.jar` already on the box.
- **Later updates can replace the device tree:** each kernel now boots with
  its own device tree (current kernel: 48 MiB, fallback and rescue: 52 MiB).
  `jmsc200a-kernel install IMG DTB` tries a new kernel and device tree
  together and the rescue system restores both if they fail, so beta3 to
  later releases should not need a fresh install like beta2 to beta3 did.
  `sudo jmsc200a-kernel status` shows `device tree updates: supported`.
  Tested offline (byte-identical boot settings from both builders, 9
  install/repair cases). *Tested on the box:* a real kernel and device tree
  update was confirmed after the two-minute check, and the fallback device
  tree stayed untouched.

- **Installation, both images: clearer waiting.** While the box installs itself,
  the installer on the PC prints every minute which phase it sees (rescue
  system, unpacking Debian) and how long it has been waiting, and it now waits
  up to 45 minutes. The guide explains that during the first start the TV shows
  **only the boot logo for about 15 minutes** (Desktop image; about 5 minutes
  for the server image), and that the box must not be unplugged then. If
  Android came back, [docs/RECOVERY.md](docs/RECOVERY.md#c-the-installation-did-not-finish)
  explains how to install again with your original backup. A new tool,
  `box/rescue-retry-first-start.sh`, finishes an installation whose first start
  was interrupted, from the rescue system. Tested offline (both installers
  against a simulated box in 6 situations each; the tool in 11 cases); not yet
  used on a box.

### Upstream

Many of the kernel changes for this box have been sent to the Linux kernel mailing
lists and are under review; maintainers have acked some of them. None are
merged into mainline Linux yet. Until they are, the kernel comes from this
project.

### Known limitations

- **During the first start of the installation the TV shows only the boot
  logo** for about 15 minutes (Desktop image; about 5 for the server image),
  with no progress. Don't unplug the box then: see
  [docs/INSTALL.md](docs/INSTALL.md#step-4-wait). Progress on the TV is planned
  for beta4.
- **MPEG-4 Part 2 (DivX, Xvid)** is decoded on the CPU.
- **The login screen after logging out is a text screen** (tuigreet; a
  keyboard is needed to log in again). Automatic login at start-up and the
  desktop/Kodi switch do not use it. A graphical login screen is planned for
  beta4.
- **Kodi's "Direct To Plane" output** (video placed straight on a display
  plane) shows the video in shades of green on this hardware; the Desktop
  image uses Kodi's EGL method, which shows correct colours. Display driver
  fix planned for beta4.
- **A damaged or unusual video file can make the hardware video decoder
  time out;** in rare cases this can make the system unstable until a
  restart. A fix that stops the decoder safely is planned for beta4.
- **Dolby Atmos** only by passthrough to a receiver or soundbar; the box does
  not decode Atmos itself.
- **Streaming DRM:** Widevine L3 only, in Brave only, usually up to 720p
  (depends on the service). No Widevine L1 (Netflix, Prime Video, Disney+ in
  HD/4K): that needs Android's closed parts and per-device certification.
- **No Dolby Vision** (needs Amlogic's licensed hardware path).
- **Not in beta3, planned for beta4:** deep idle states (cpuidle),
  suspend/resume, IR remote, HDMI-CEC, hardware video encoders, hardware
  deinterlacer, keeping the boot logo itself on screen until the console
  draws (cosmetic), and a faster path for GStreamer players that copy each
  frame through the CPU (4K H.264 is slower there than in players that show
  frames straight on the screen).
- Vulkan is experimental and off by default; OpenGL ES 3.1 is supported.
- Only the `_b`-active layout has been used on hardware. Tested on the
  author's units only.

Claude Opus (Anthropic) assisted with the kernel changes, the tests and the
release preparation.

## 0.1.0-beta2 (pre-release)

Added after the beta2 release (update tool):

- Upgrade installed boxes without reinstalling: `jmsc200a-update` and a
  `jmsc200a-linux-update-VERSION.tar.gz` bundle with the kernel and its
  modules. The new modules are installed beside the current ones, and
  the kernel goes through the existing trial and automatic fallback.
  Guide: [docs/UPDATES.md](docs/UPDATES.md#upgrading-an-installed-box-to-a-new-release).
- The beta2 update bundle is published separately for beta1 boxes. It
  contains the same kernel and modules as the beta2 ZIP. On the build
  host, the update script passed its error checks and a full run in a
  copy of the beta1 system; it has not yet been run on a JMSC200A.
  Claude Opus (Anthropic) assisted with the update tool and guide.

Beta2 release:

- Fix [#3](https://github.com/themayankraut/linux-amlogic-sc2-images/issues/3):
  RTL8822ES can start Wi-Fi when the box supplies only runtime firmware.
  Wake-on-WLAN and scheduled scans are advertised only with the optional
  image. Thanks to dexapro-on-lexapro for the report and workaround.
- Rebuild Linux `7.3.9-jmsc200a` and its modules from `d1b216ba34a6`
  plus the RTL8822E fix (source tree `07957905b3607544f42ed279a12174bbd1a657f6`)
  with [board config 0573211](https://github.com/themayankraut/linux-amlogic-sc2-patches/commit/0573211d16e4b1722797ac9e4209a98e430bd7f6).
  Enables Docker bridge networking, NAT and port publishing. Docker is
  not preinstalled.
- On a development JMSC200A, Docker 26.1.5 with iptables-nft reached
  the internet from a container and served HTTP to a PC through a
  published port. This was a kernel test, not a full beta2 installation.
- Wi-Fi and Bluetooth disconnect reports remain under investigation.

- Document the kernel configuration needed for Docker bridge networking
  and published ports, with a pre-packaging check for image builders
  ([#2](https://github.com/themayankraut/linux-amlogic-sc2-images/issues/2)).
  The beta1 download still contains the original kernel and modules.

## 0.1.0-beta1 (pre-release)

The `v0.1.0-beta1` tag was corrected from `3df336e` to `cf90b8e`, the commit used to
build the published installer. The release assets are unchanged. If you fetched the
original tag, refresh it with `git fetch origin +refs/tags/v0.1.0-beta1:refs/tags/v0.1.0-beta1`.

ZIP SHA-256: `6ed9019cda889912eaf48be5b21be7c2a4a0f6577d441ae525259200ad116e58`.

First installable release: `jmsc200a-linux-0.1.0-beta1.zip` with a PC installer for Windows
(`install.bat`) and Linux (`install.sh`).

- Debian 13 (trixie) arm64, built with debootstrap; NetworkManager (`nmtui` for Wi-Fi), SSH,
  `sudo`, avahi (`jmsc200a.local`), btrfs snapshots before every `apt` run and daily.
- Kernel: mainline Linux 7.3.9 + the SC2/JMSC200A series, `sc2-v7.3.9` tag `sc2-v7.3.9-v5.2`
  (published commit `d1b216ba34a6`, same tree as the build at `c2edde420b`).
- Installer: file verification, adb download offer, root detection (adb root / `su`), read-only box
  check, verified full backup to the PC, user account and optional SSH key, typed
  `I ACCEPT THE RISK`, unattended stage 2 and first start, waiting for Linux on the network,
  diagnostics, return to stock Android over SSH or adb.
- Wi-Fi/Bluetooth firmware taken from each box's own Android at installation (`jmsc200a-fw`).
- Bundle offline installation and recovery guides with the installer. Check that the
  Debian system archive is present in the rescue image before packaging.
- Boot ladder: current kernel x2, fallback kernel, rescue system (held once it has started), Android.
  The rescue system now runs the mainline fallback kernel; no vendor kernel or vendor module is
  used.
- No keys, passwords, fixed addresses or firmware in the images; SSH host keys are created on
  each box.
- Fixed first-login account creation with the ARM64 BusyBox initramfs. The TV now shows
  Ethernet IPv4 and separate login instructions for Debian and rescue. Windows discovery
  also tries IPv6.
- Confirm boots after two minutes and multi-user startup. A fallback boot cannot approve
  a failed trial. Preserve pending repair if writing the previous kernel back fails.
  Leave the boot counter unchanged if the cache cannot be mounted to check for a trial.
- Detect the inactive boot partition automatically. Cross-check Android, both U-Boot
  copies and the backup before installation. Use the selected partition through recovery.

### Test log

The box-side flow (check, backup, stage 1, rescue, stage 2, fresh install, snapshots, rollback from
Linux and from the rescue system, kernel trial promotion and rejection, env copy divergence, return
to stock with factory reset) was tested on a second JMSC200A (hardware id V06, Android 24.2.15,
slot `_b`) on 2026-12-17 with the development build (vendor-kernel rescue). Offline for this
release: env generator Python/C byte-identical, shell syntax and shellcheck, PowerShell parse.
On December 18 the mainline-rescue installer reached Debian first boot on box 2 after a
verified PC backup, but account provisioning failed. The fix passed an offline ARM64 test.
The Windows retest with `2e1cbeb` verified 33 backup images, selected `boot_a` and booted
Debian through mainline rescue. The read-only `boot_b` matched its backup SHA-256. SSH key
and password login, sudo and the Ethernet login banner passed. The updater refused an early
update. Boot confirmation reset both environment copies at 124 seconds and created a daily
snapshot. Rolling back a manual snapshot removed a new file in `/etc` and kept one in `/home`.
Reinstalling the packaged kernel as a trial left it pending on attempt 1 until the timer
promoted it at 124 seconds and cleared the marker.

On a second trial of the same image, two early reboots selected the fallback at offset
zero. Attempt 3 refused promotion at 125 seconds. Rescue restored the good kernel, verified
both counter copies and restarted Debian at offset 24 MiB. The trial marker was gone;
the restored kernel and active Android boot partition matched their expected SHA-256 hashes.
The cache-mount failure regression passed with simulated mounts on x86-64 and the V06 box.

**Remaining hardware checks:** validate the rebuilt ZIP including the cache guard
and exercise stock restore with the updated mainline rescue build.

### Known limitations

- Only the `_b`-active layout has been used on hardware. Both slot directions have
  offline coverage.
- No hardware video decoding, HDMI audio, CEC or IR remote yet; CPU limited to 1512 MHz.
- No automatic rollback after failed starts (rescue system + `jmsc200a-rollback` instead).
- Tested on the author's units only.
