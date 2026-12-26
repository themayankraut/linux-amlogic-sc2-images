# Desktop image

> **Beta3:** the Desktop image (`jmsc200a-linux-desktop-0.1.0-beta3.zip`) is a second download
> of the same beta3 release. It is added after the server image, once its video playback fix
> (mpv and Firefox) is done and the author has tried it on a screen. Installing it and the
> desktop starting and logging in by itself are *tested on the box* (on a second, stock box).
> Video in mpv and Firefox, and Kodi, are *pending*; the Bluetooth codecs *need testers*.
> For the Jio JMSC200A only, like the server image. It installs exactly like the server image:
> [INSTALL.md](INSTALL.md).

The Desktop image is the same release as the server image (kernel, installer, rescue system,
updates) with a desktop in the installed Linux system:

- LXQt on Wayland (labwc), dark theme, large text and pointer for a TV; the screen never blanks
  by itself.
- The box logs in automatically at every start. After logging out, the login screen offers
  "LXQt (Wayland)" or "Kodi". No automatic login: `sudo touch /etc/jmsc200a/no-autologin`.
- Kodi, Firefox, mpv, Showtime ("Video Player"), PipeWire with Bluetooth headphones (LDAC,
  aptX, aptX HD, LC3), NetworkManager, display settings (wdisplays). TV remote control over
  HDMI-CEC is planned for beta 4; Kodi's CEC support is already built in.
- The front LED and the reset pinhole behave as in the server image.

Video formats, players and checks: `/usr/local/share/doc/jmsc200a/MEDIA.txt` on the box.

## Video players

Kodi uses the box's video decoder directly (V4L2), the path that was tested on the box with test
clips. mpv and Firefox use it through VA-API (`libva-v4l2-request`); a fix for HEVC video there is
being finished for this image. Video in mpv and Firefox: *pending*.

Mesa 26.1 (the GPU driver in the image) can free memory while the GPU is still drawing the
last picture of a program that is closing. The kernel then logs GPU errors ("Unhandled Page
fault", "JOB_BUS_FAULT", "gpu sched timeout") and the screen can pause for up to half a second;
the GPU recovers by itself. Mesa 26.3 fixes it (planned for beta 4). Until then the default
mpv settings of the user the installer creates (`~/.config/mpv/mpv.conf`) contain
`opengl-glfinish=yes`, which makes mpv wait for the GPU to finish each picture, so closing mpv
no longer triggers the errors. If you removed that line or use your own `mpv.conf`, add
`opengl-glfinish=yes` to `~/.config/mpv/mpv.conf`. Other OpenGL programs (Kodi, Firefox) can
still show the errors when they close.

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

## Optional extras (each asks before installing anything)

| Command | What |
|---|---|
| `sudo jmsc200a-browser brave` | Brave browser from Brave's repository |
| `sudo jmsc200a-widevine install` | Widevine L3 (DRM video) from Google, for Brave, usually up to 720p (service dependent); Firefox for Linux arm64 has no Widevine support yet |
| `sudo jmsc200a-bt-aac install PLUGIN.deb` | AAC for Bluetooth headphones (non-free Fraunhofer FDK AAC library from Debian) |
