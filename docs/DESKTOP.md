# Desktop image

> **Beta3.1:** the Desktop image (`jmsc200a-linux-desktop-0.1.0-beta3.1.zip`) is the second
> download of the release, next to the server image. The desktop is unchanged since beta3; the
> test results below are from the beta3 Desktop image. A box installed with the beta3 Desktop
> image is updated with the same update bundle as a server box (see
> [UPDATES.md](UPDATES.md#beta3-to-beta31)). With beta3: installing it and the desktop starting and
> logging in by itself are *tested on the box* (on a second, stock box). Video in mpv and
> Firefox, and Kodi: mpv and Kodi *tested on the box* (H.264 and HEVC in hardware, 4K60 HEVC
> included, on the author's screen; re-checked without a screen for this build). Firefox played H.264
> in hardware on the author's screen with an earlier build (a local test page); YouTube in
> Firefox (H.264 through the new setting) was not re-tested on the box for this build.
> The Bluetooth codecs *need testers*.
> For the Jio JMSC200A only, like the server image. It installs exactly like the server image:
> [INSTALL.md](INSTALL.md).

The Desktop image is the same release as the server image (kernel, installer, rescue system,
updates) with a desktop in the installed Linux system:

- LXQt on Wayland (labwc), dark theme, large text and pointer for a TV; the screen never blanks
  by itself (to turn the picture off after 30 minutes without input:
  `sudo apt install swayidle`, then add
  `swayidle -w timeout 1800 "wlopm --off \*" resume "wlopm --on \*" >/dev/null 2>&1 &`
  to `~/.config/labwc/autostart`; videos playing keep it on).
- The box logs in automatically at every start. After logging out, the login screen offers
  "LXQt (Wayland)" or "Kodi". No automatic login: `sudo touch /etc/jmsc200a/no-autologin`.
- Kodi, Firefox, mpv, Showtime ("Video Player"), PipeWire with Bluetooth headphones (LDAC,
  aptX, aptX HD, LC3), NetworkManager, display settings (wdisplays). TV remote control over
  HDMI-CEC is planned for beta 4; Kodi's CEC support is already built in.
- The front LED and the reset pinhole behave as in the server image.

Video formats, players and checks: `/usr/local/share/doc/jmsc200a/MEDIA.txt` on the box.

## First steps on the TV

- **Wi-Fi:** the network icon at the bottom right of the panel (nm-tray). **Bluetooth:** the
  Bluetooth icon next to it (Blueman): pair headphones, keyboards and remotes there.
- **Time zone:** the box starts in UTC. Set yours once, e.g. `sudo timedatectl set-timezone Asia/Kolkata`
  (list: `timedatectl list-timezones`); the panel clock follows after logging in again.
- **Keyboard layout:** US by default. Change `XKB_DEFAULT_LAYOUT=us` in `~/.config/labwc/environment`
  (e.g. `gb`, `de`, `in`) and log out and in again; LXQt's own keyboard settings do not apply to labwc.
- **Picture cut off at the edges:** set the TV's picture size to "Just Scan", "Screen Fit" or
  "1:1 pixel" for this HDMI input (TVs zoom in a little by default).
- **Screen size and resolution:** *Display settings* (wdisplays) changes the resolution and the
  scale at once, but only until you log out. To keep a setting, write it into
  `~/.config/kanshi/config`, for example for a 4K TV shown at 1080p:

  ```
  profile {
    output HDMI-A-1 mode 1920x1080@60Hz scale 1
  }
  ```

  (`wlr-randr` lists the outputs and modes; the file is read at every login.)
- **Default programs:** pictures open in LXImage, videos and music in mpv, web pages and PDFs in
  Firefox. Change them in the file manager: right click > *Open With...* > *Set selected application
  as default*.
- **Volume:** desktop programs start at full volume on HDMI, so the TV's remote sets the level;
  the volume keys and the panel's volume control change it from there (remembered). Bluetooth
  headphones start at PipeWire's lower default. Kodi has its own volume.
- **Start in Kodi instead of the desktop:** `echo kodi | sudo tee /etc/jmsc200a/autologin-session`
  (back to the desktop: `sudo rm /etc/jmsc200a/autologin-session`); no automatic login at all:
  `sudo touch /etc/jmsc200a/no-autologin`. Leaving Kodi still brings up the desktop.
- **Memory:** compressed swap in RAM (zram, up to half of the memory) gives Firefox and other large
  programs room on a 2 GB box; `swapon --show` and `zramctl` show it.
- **Suspend** is not offered (the box has no tested way to wake up again); use Shut Down.

## Keyboard and remote

The desktop works with a keyboard alone (no mouse needed), for example a wireless keyboard with
a USB receiver or a Bluetooth keyboard remote.

| Keys | What it does |
|---|---|
| Super (press and release) | Open or close the LXQt main menu; arrows, Enter, or type to search |
| In the menu: type `shutdown`, `reboot` or `logout`, Enter | Shut down, restart or log out (asks first); `leave` opens the Leave dialog |
| In the menu: Tab, then Space | The buttons at the top: Tab twice = Configuration Center, three times = Leave, then Space (Enter does not press them) |
| Ctrl+Alt+Delete | Leave dialog: log out, shut down, reboot (arrows + Enter or Space; Escape cancels) |
| Super+D | Minimize all windows: back to the desktop icons |
| Arrow keys, Enter (on the desktop) | Select and open Home, Trash, Computer and other desktop icons |
| Alt+Tab | Next window (also minimized ones) |
| Alt+F4 | Close the window; the desktop icons get the keyboard after the last one |
| Alt+F2 or Alt+Space | Run a program by name (LXQt Runner) |
| Super+P | File manager |
| Super+Return | Terminal (QTerminal); F12 = drop-down terminal |
| Super+F | Text editor (FeatherPad) |
| Volume keys, mute key | Volume of HDMI or Bluetooth audio |
| Power key (keyboards that have one) | Leave dialog: log out, restart, shut down |
| Ctrl+Shift+R | Reload the labwc settings (`~/.config/labwc/rc.xml`) |

The keys are set in `~/.config/labwc/rc.xml` (`<keyboard>` section); log out and in again
after changing it, or press Ctrl+Shift+R. In the Leave dialog, Suspend and Hibernate are shown
greyed out (not available on this box), and Lock screen is not set up (no screen locker is
installed). Shut down, Reboot and Log out always ask first; Escape or No cancels.

The panel's Quick Launch buttons next to the menu start Firefox, Kodi, the file manager and the
terminal (right click on a button to remove it; drag a menu entry onto the panel to add one).

From another computer (SSH, see the README): `sudo systemctl start jmsc200a-switch-session@lxqt.service`
starts a fresh desktop session on the TV, and `... @kodi.service` switches to Kodi.

## Kodi

Start Kodi from the menu (*Sound & Video* > *Kodi*): the desktop closes (save your work first) and
Kodi takes over the TV. *Power* > *Exit* in Kodi brings the desktop back, without logging in. Kodi
can also be chosen on the login screen after logging out (F3 picks the session). Without automatic
login (`/etc/jmsc200a/no-autologin`) the menu entry does nothing and leaving Kodi shows the login
screen.

Kodi plays its sound straight to HDMI (needed for receiver passthrough), so Bluetooth headphones
are not available inside Kodi; use mpv or Firefox for them.

## Video players

Kodi uses the box's video decoder directly (V4L2) and shows the frames through the GPU (Kodi's EGL
method). Kodi: started from the menu, played H.264 1080p, HEVC 4K60 and VP9 4K60 with hardware
decoding and correct colours and a test tone over HDMI, and returned to the desktop by itself.
*Tested on the box* (real monitor). Playback, including HEVC and VP9 at 4K60, looked smooth on the
author's monitor (VP9 with the earlier build; Kodi now decodes VP9 in software, see below). Kodi's other output method, "Direct To Plane", shows the video in shades of green
on this hardware (display driver, planned for beta 4); the image does not use it.

mpv and Firefox use it through VA-API (`libva-v4l2-request`): H.264 and 8-bit HEVC are decoded in
hardware, bit-exact against software decoding (*tested on the box* with test clips; in mpv also on
the author's screen). 10-bit HEVC is decoded in software in mpv and Firefox (the players switch by
themselves), which may stutter, above all at 4K.

AV1 and VP9 are decoded in software in every player on the Desktop image (mpv, Firefox, Kodi,
GStreamer players) in beta 3. VP9: the decoder driver does not yet do VP9's backward probability
adaptation, which most VP9 videos need (libvpx's default, and YouTube's); such videos showed green
pictures. On YouTube, Firefox gets H.264 instead, decoded in hardware up to 1080p (no 4K on YouTube
in beta 3); H.264 and HEVC files, 4K HEVC included, still play in hardware, and 4K VP9 files may
stutter. Hardware VP9 is planned for beta 4, and AV1 hardware decoding returns once the decoder
handles errors safely (beta 4). A damaged or unusual video file can make the hardware
video decoder time out; in rare cases this can make the system unstable until a restart. A fix that
stops the decoder safely is planned for beta 4. Video in Firefox on a screen: H.264 in hardware on
the author's screen with an earlier build (a local test page); YouTube in Firefox (H.264 through
the new setting) was not re-tested on the box for this build.

The Desktop image ships Mesa 26.1.6 with the upstream fix for GPU errors and a short pause when a
program that draws with the GPU closes (Mesa MR 44680, from Mesa 26.3). *Tested on the box:* 0 GPU
faults in 90 test cycles (18 before). An apt pin (`/etc/apt/preferences.d/jmsc200a-mesa-backports`)
keeps this build until Debian's Mesa 26.3 or newer reaches trixie-backports; that version has the
fix and replaces ours on the next upgrade. A Debian security update for Mesa 26.1 or 26.2 would need
a rebuild of ours (it would be held back by the pin). The default mpv settings
(`~/.config/mpv/mpv.conf`) still contain `opengl-glfinish=yes`, the earlier workaround for this
bug: it is harmless (no extra dropped frames with hardware-decoded video, measured on the box) and
can stay.

The compositor (labwc) is also our build, 0.8.3-1jmsc2: Debian's 0.8.3 with keyboard focus
fixes (see [Keyboard and remote](#keyboard-and-remote)). An apt pin
(`/etc/apt/preferences.d/jmsc200a-labwc`) keeps it over Debian updates of 0.8.3, which lack the
fixes; a newer labwc from Debian (0.8.4 or later) replaces it on the next upgrade.

## Monitor showing another input at start-up

Some monitors and HDMI switches keep the HDMI cable "plugged" for the box while they show
another input, but do not tell the box their picture modes (EDID) until the box's input is
selected. The box treats such a screen as not connected until it can read the EDID, and checks
again every few seconds: when you switch the monitor to the box, the desktop (or the text
console) appears within about 3 seconds, without logging in again.

A screen that never sends an EDID at all (rare, some old adapters) shows as not connected; it
had no picture modes before either. It needs a forced mode (advanced: a firmware EDID through
the `drm.edid_firmware` parameter, or `video=HDMI-A-1:1920x1080@60e` on the kernel command line).

## Firefox and its media sandbox

Firefox uses the box's hardware video decoder through VA-API. Firefox decodes video in a
separate, sandboxed process (RDD), and that sandbox does not yet allow the device the decoder
needs (Mozilla bug 2080696). The Desktop image therefore turns this one sandbox off
(`MOZ_DISABLE_RDD_SANDBOX=1` in `/etc/environment.d/51-jmsc200a-firefox-rdd.conf`):

- with it off (default): smooth hardware-decoded video, little CPU load; a flaw in Firefox's
  video decoding code is no longer contained by that sandbox (the other Firefox sandboxes stay on);
- with it on: Firefox decodes video in software (higher CPU load, 1080p may stutter).

```
jmsc200a-browser firefox-sandbox status
sudo jmsc200a-browser firefox-sandbox on     # keep the sandbox, software video
sudo jmsc200a-browser firefox-sandbox off    # hardware video (default)
```

Log out and in again after a change.

Check that Firefox decodes in hardware: open `about:support` and look at *Media* >
*Codec Support* (the "Hardware Decoding" column) while a video plays.

## Optional extras (each asks before installing anything)

| Command | What |
|---|---|
| `sudo jmsc200a-browser brave` | Brave browser from Brave's repository |
| `sudo jmsc200a-widevine install` | Widevine L3 (DRM video) from Google, for Brave, usually up to 720p (service dependent); Firefox for Linux arm64 has no Widevine support yet |
| `sudo jmsc200a-bt-aac install PLUGIN.deb` | AAC for Bluetooth headphones (non-free Fraunhofer FDK AAC library from Debian) |
