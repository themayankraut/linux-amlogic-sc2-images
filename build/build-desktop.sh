#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Turn the main root filesystem of a release into the "Desktop" variant:
# LXQt 2.1 on Wayland with labwc, greetd/tuigreet (autologin, session choice
# LXQt or Kodi), PipeWire with Bluetooth hi-res codecs and HDMI passthrough,
# Firefox (Mozilla's repository) with VA-API hardware decoding, mpv,
# Showtime, Kodi, NetworkManager tray, TV-friendly defaults. Runs after
# build-rootfs.sh (+ refresh-scripts.sh) on the same OUT_DIR; the rescue
# system and everything else of the release stay as in the server image.
# build-release.sh calls it with VARIANT=desktop only, so server images are
# not affected.
#
#   build-desktop.sh REPO_DIR ROOTFS_DIR DEBS_DIR
#     ROOTFS_DIR: OUT_DIR of build-rootfs.sh (main/ is changed)
#     DEBS_DIR:   jmsc200a-libva-v4l2-request_*.deb,
#                 jmsc200a-lxqt-wayland-session_*.deb and
#                 jmsc200a-gst-v4l2codecs-fix_*.deb (required),
#                 jmsc200a-ffmpeg-v4l2request_*.deb + jmsc200a-kodi_*.deb
#                 (optional; without them Debian's Kodi 21 is installed),
#                 mesa-libgallium, libgbm1, libegl-mesa0, libglx-mesa0 and
#                 libgl1-mesa-dri _*jmsc*_arm64.deb (optional, all five or none:
#                 our Mesa build with the panfrost exit fix; without them
#                 Mesa comes from trixie-backports),
#                 labwc_*jmsc*_arm64.deb (optional: our labwc 0.8.3 build with
#                 the keyboard focus fixes; without it Debian's labwc)
set -euo pipefail
REPO=$(readlink -f "$1"); M=$(readlink -f "$2")/main; DEBS=$(readlink -f "$3")
log() { echo "[desktop $(date +%H:%M:%S)] $*"; }
die() { echo "build-desktop: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run as root"
[ -x "$M/sbin/init" ] || die "no main root filesystem in $2"
for p in jmsc200a-libva-v4l2-request jmsc200a-lxqt-wayland-session jmsc200a-gst-v4l2codecs-fix; do
	ls "$DEBS"/${p}_*.deb >/dev/null 2>&1 || die "missing $p .deb in $DEBS"
done
# DESKTOP_CONFIG_ONLY=1 (build-release.sh with a cached desktop stage): packages are already
# installed; only the configuration below is applied again
if [ "${DESKTOP_CONFIG_ONLY:-0}" != 1 ]; then
bash "$REPO/build/qemu-binfmt.sh"

PKGS="libgl1-mesa-dri mesa-libgallium libegl-mesa0 libegl1 libgles2 libgbm1
 labwc xwayland swaybg wlr-randr kanshi wdisplays wlopm
 lxqt-session lxqt-panel lxqt-runner lxqt-config lxqt-about lxqt-policykit lxqt-notificationd
 lxqt-qtplugin lxqt-themes lxqt-sudo pcmanfm-qt gvfs udisks2 systemd-zram-generator qterminal featherpad lximage-qt
 pavucontrol-qt nm-tray blueman qt6-wayland xdg-desktop-portal-lxqt xdg-desktop-portal-wlr
 xdg-user-dirs xdg-utils qt6-style-kvantum qt-style-kvantum-themes breeze-icon-theme
 breeze-cursor-theme adwaita-icon-theme fonts-dejavu-core fonts-liberation2 fonts-noto-color-emoji
 greetd tuigreet
 pipewire pipewire-pulse pipewire-alsa wireplumber libspa-0.2-bluetooth bluez rtkit
 libva2 libva-drm2 libva-wayland2 vainfo
 mpv gstreamer1.0-plugins-good gstreamer1.0-plugins-bad gstreamer1.0-libav
 gstreamer1.0-pipewire gstreamer1.0-tools showtime gpg"

mounts_on() {
	mount --bind /dev "$M/dev"; mount --bind /dev/pts "$M/dev/pts"
	mount -t proc proc "$M/proc"; mount -t sysfs sys "$M/sys"
}
mounts_off() { for m in dev/pts dev proc sys; do umount -l "$M/$m" 2>/dev/null || true; done; }
trap mounts_off EXIT
in_root() { chroot "$M" /usr/bin/env DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 "$@"; }

printf '#!/bin/sh\nexit 101\n' > "$M/usr/sbin/policy-rc.d"; chmod 755 "$M/usr/sbin/policy-rc.d"
mounts_on
# our Mesa build (same version for all five: they depend on each other with '=')
MESA_PKGS="mesa-libgallium libgbm1 libegl-mesa0 libglx-mesa0 libgl1-mesa-dri"
MESA_DEBS=""
rm -rf "$M/tmp/mesa"
n=0; for p in $MESA_PKGS; do ls "$DEBS"/${p}_*jmsc*_arm64.deb >/dev/null 2>&1 && n=$((n + 1)); done
if [ $n = 5 ]; then
	mkdir -p "$M/tmp/mesa"
	for p in $MESA_PKGS; do cp "$DEBS"/${p}_*jmsc*_arm64.deb "$M/tmp/mesa/"; done
	[ "$(for f in "$M"/tmp/mesa/*.deb; do dpkg-deb -f "$f" Version; done | sort -u | wc -l)" = 1 ] ||
		die "the Mesa .debs in $DEBS have different versions"
	MESA_DEBS=$(cd "$M" && ls tmp/mesa/*.deb | sed 's#^#/#' | paste -sd' ')
	log "Mesa: our build $(dpkg-deb -f "$M/tmp/mesa/mesa-libgallium_"*.deb Version)"
elif [ $n != 0 ]; then
	die "only $n of the 5 Mesa .debs ($MESA_PKGS) in $DEBS: all or none"
fi
# our labwc build (keyboard focus fixes for a TV used with a keyboard only)
LABWC_DEB=""
rm -rf "$M/tmp/labwc"
n=$(ls "$DEBS"/labwc_*jmsc*_arm64.deb 2>/dev/null | wc -l)
if [ "$n" = 1 ]; then
	mkdir -p "$M/tmp/labwc"
	cp "$DEBS"/labwc_*jmsc*_arm64.deb "$M/tmp/labwc/"
	LABWC_DEB=$(cd "$M" && ls tmp/labwc/*.deb | sed 's#^#/#')
	log "labwc: our build $(dpkg-deb -f "$M$LABWC_DEB" Version)"
elif [ "$n" != 0 ]; then
	die "$n labwc_*jmsc*_arm64.deb in $DEBS: at most one"
fi
log "packages"
in_root apt-get update -q
# shellcheck disable=SC2086
in_root apt-get install -y -q $PKGS $MESA_DEBS $LABWC_DEB
if [ -n "$LABWC_DEB" ]; then
	want=$(dpkg-deb -f "$M$LABWC_DEB" Version)
	[ "$(in_root dpkg-query -W -f '${Version}' labwc)" = "$want" ] || die "labwc is not $want after apt"
	rm -rf "$M/tmp/labwc"
fi
if [ -n "$MESA_DEBS" ]; then
	want=$(dpkg-deb -f "$M/tmp/mesa/mesa-libgallium_"*.deb Version)
	for p in $MESA_PKGS; do
		[ "$(in_root dpkg-query -W -f '${Version}' "$p")" = "$want" ] || die "$p is not $want after apt"
	done
	rm -rf "$M/tmp/mesa"
fi
log "JMSC200A packages (VA-API driver, LXQt Wayland session, Kodi)"
rm -rf "$M/tmp/debs"; mkdir -p "$M/tmp/debs"
cp "$DEBS"/jmsc200a-libva-v4l2-request_*.deb "$DEBS"/jmsc200a-lxqt-wayland-session_*.deb \
	"$DEBS"/jmsc200a-gst-v4l2codecs-fix_*.deb "$M/tmp/debs/"
if ls "$DEBS"/jmsc200a-kodi_*.deb "$DEBS"/jmsc200a-ffmpeg-v4l2request_*.deb >/dev/null 2>&1; then
	cp "$DEBS"/jmsc200a-kodi_*.deb "$DEBS"/jmsc200a-ffmpeg-v4l2request_*.deb "$M/tmp/debs/"
	KODI=""
else
	log "no JMSC200A Kodi build in $DEBS: Debian's Kodi 21 (hardware decoding through VA-API)"
	KODI=kodi
fi
in_root sh -c "apt-get install -y -q /tmp/debs/*.deb $KODI"
rm -rf "$M/tmp/debs"

log "Firefox from Mozilla's repository (pinned signing key)"
install -m 755 "$REPO/rootfs/jmsc200a-browser.sh" "$M/usr/local/sbin/jmsc200a-browser"
in_root /usr/local/sbin/jmsc200a-browser firefox --yes
mounts_off
fi

log "configuration"
# helper scripts (again here so a cached desktop stage gets the current versions)
install -m 755 "$REPO/rootfs/jmsc200a-browser.sh" "$M/usr/local/sbin/jmsc200a-browser"
install -m 755 "$REPO/rootfs/jmsc200a-widevine.sh" "$M/usr/local/sbin/jmsc200a-widevine"
# opt-in AAC for Bluetooth: only the installer; no fdk-aac and no plugin in the image
install -m 755 "$REPO/rootfs/jmsc200a-bt-aac.sh" "$M/usr/local/sbin/jmsc200a-bt-aac"
R=$REPO/rootfs; MD=$R/media; DD=$R/desktop
crlf() { sed 's/\r$//' "$1" > "$2"; chmod "${3:-644}" "$2"; }
mkdir -p "$M/etc/environment.d" "$M/etc/profile.d" "$M/etc/firefox/policies" \
	"$M/etc/wireplumber/wireplumber.conf.d" "$M/usr/share/alsa/cards" "$M/usr/share/wayland-sessions" \
	"$M/usr/local/share/doc/jmsc200a" "$M/etc/systemd/system/greetd.service.d" "$M/etc/jmsc200a"
# media: VA-API for all sessions, Firefox policy, Bluetooth codecs, HDMI passthrough
crlf "$MD/50-jmsc200a-vaapi.conf" "$M/etc/environment.d/50-jmsc200a-vaapi.conf"
crlf "$MD/jmsc200a-vaapi.sh" "$M/etc/profile.d/jmsc200a-vaapi.sh"
# beta3: GStreamer decodes AV1 in software (hardware decoder timeouts not yet safe)
crlf "$MD/52-jmsc200a-gst-av1.conf" "$M/etc/environment.d/52-jmsc200a-gst-av1.conf"
crlf "$MD/jmsc200a-gst-av1.sh" "$M/etc/profile.d/jmsc200a-gst-av1.sh"
# Firefox hardware decoding: RDD sandbox off by default (owner decision);
# switch: jmsc200a-browser firefox-sandbox on|off
crlf "$MD/51-jmsc200a-firefox-rdd.conf" "$M/etc/environment.d/51-jmsc200a-firefox-rdd.conf"
echo 'export MOZ_DISABLE_RDD_SANDBOX=1' > "$M/etc/profile.d/jmsc200a-firefox-rdd.sh"
crlf "$MD/jmsc200a-firefox-policies.json" "$M/etc/firefox/policies/policies.json"
crlf "$MD/51-jmsc200a-bluetooth.conf" "$M/etc/wireplumber/wireplumber.conf.d/51-jmsc200a-bluetooth.conf"
crlf "$MD/52-jmsc200a-hdmi-passthrough.conf" "$M/etc/wireplumber/wireplumber.conf.d/52-jmsc200a-hdmi-passthrough.conf"
crlf "$MD/axg-sound-card.conf" "$M/usr/share/alsa/cards/axg-sound-card.conf"
crlf "$MD/MEDIA.txt" "$M/usr/local/share/doc/jmsc200a/MEDIA.txt"
# Kodi session at the login screen
crlf "$MD/jmsc200a-kodi-session.sh" "$M/usr/local/bin/jmsc200a-kodi-session" 755
crlf "$MD/jmsc200a-kodi.desktop" "$M/usr/share/wayland-sessions/jmsc200a-kodi.desktop"
# ... and from the LXQt menu, back to the desktop on leaving Kodi (no login screen;
# Kodi runs on GBM only, so it cannot run inside the desktop)
crlf "$DD/jmsc200a-switch-session.sh" "$M/usr/local/sbin/jmsc200a-switch-session" 755
crlf "$DD/jmsc200a-switch-session@.service" "$M/etc/systemd/system/jmsc200a-switch-session@.service"
mkdir -p "$M/etc/polkit-1/rules.d" "$M/usr/local/share/applications"
crlf "$DD/50-jmsc200a-switch-session.rules" "$M/etc/polkit-1/rules.d/50-jmsc200a-switch-session.rules"
# file manager (udisks2): the internal eMMC (Android, factory and system partitions) stays hidden
mkdir -p "$M/etc/udev/rules.d"
crlf "$DD/80-jmsc200a-hide-emmc.rules" "$M/etc/udev/rules.d/80-jmsc200a-hide-emmc.rules"
# compressed swap in RAM (zram, half of the memory) and swap settings that suit it
crlf "$DD/zram-generator.conf" "$M/etc/systemd/zram-generator.conf"
mkdir -p "$M/etc/sysctl.d"
crlf "$DD/90-jmsc200a-zram.conf" "$M/etc/sysctl.d/90-jmsc200a-zram.conf"
KODI_ICON=multimedia-video-player
for s in 256x256 128x128 64x64 48x48; do
	f=/opt/jmsc200a-media/share/icons/hicolor/$s/apps/kodi.png
	[ -f "$M$f" ] && { KODI_ICON=$f; break; }
done
sed -e 's/\r$//' -e "s|^Icon=.*|Icon=$KODI_ICON|" "$MD/jmsc200a-kodi-menu.desktop" \
	> "$M/usr/local/share/applications/jmsc200a-kodi.desktop"
# greetd: autologin user filled in at start (account made at installation)
crlf "$DD/jmsc200a-greetd-config.sh" "$M/usr/local/sbin/jmsc200a-greetd-config" 755
# the LXQt session through a wrapper: messages in the journal, restart after a crash
crlf "$DD/jmsc200a-desktop-session.sh" "$M/usr/local/bin/jmsc200a-desktop-session" 755
# one desktop: background with the LXQt desktop's wallpaper, desktop icons back
# when a monitor appears (started by the labwc autostart below)
crlf "$DD/jmsc200a-lxqt-desktop.sh" "$M/usr/local/bin/jmsc200a-lxqt-desktop" 755
# desktop programs start at full HDMI volume at a user's first login (the TV sets the level;
# started by the labwc autostart below, does nothing once WirePlumber has stored a volume)
crlf "$DD/jmsc200a-hdmi-volume-once.sh" "$M/usr/local/bin/jmsc200a-hdmi-volume-once" 755
crlf "$DD/greetd-jmsc200a.conf" "$M/etc/systemd/system/greetd.service.d/50-jmsc200a.conf"
# keep our labwc build (keyboard focus fixes) until Debian ships a newer labwc
mkdir -p "$M/etc/apt/preferences.d"
crlf "$DD/jmsc200a-labwc.pref" "$M/etc/apt/preferences.d/jmsc200a-labwc"
# default programs (pictures: LXImage, video and music: mpv, web and PDF: Firefox)
crlf "$DD/mimeapps.list" "$M/etc/xdg/mimeapps.list"
# menu: hide LXQt entries that do nothing on labwc (X11-only monitor and brightness
# tools, screen lock without a Wayland locker, hibernate without swap);
# /usr/local/share/applications comes before /usr/share in XDG_DATA_DIRS
mkdir -p "$M/usr/local/share/applications"
for d in lxqt-config-monitor lxqt-config-brightness lxqt-lockscreen lxqt-hibernate lxqt-suspend; do
	src=$M/usr/share/applications/$d.desktop
	[ -f "$src" ] || continue
	sed -e '/^NoDisplay=/d' -e '/^\[Desktop Entry\]/a NoDisplay=true' "$src" \
		> "$M/usr/local/share/applications/$d.desktop"
done
# UTF-8 locale for every login (pam_env reads /etc/default/locale; without it LANG is
# unset = POSIX "C": terminal programs mangle non-ASCII file names and titles). The image
# has only C.UTF-8 (built into glibc). Time zone: UTC, see docs/DESKTOP.md.
[ -s "$M/etc/default/locale" ] || echo 'LANG=C.UTF-8' > "$M/etc/default/locale"
# no suspend/hibernate offered (no tested wake-up on the box)
mkdir -p "$M/etc/systemd/sleep.conf.d"
crlf "$DD/jmsc200a-sleep.conf" "$M/etc/systemd/sleep.conf.d/50-jmsc200a.conf"
# login screen (tuigreet): only the two sessions of the image, not the bare "labwc"
SD=$M/usr/local/share/jmsc200a/sessions
rm -rf "$SD"; mkdir -p "$SD"
for s in lxqt-wayland.desktop jmsc200a-kodi.desktop; do
	[ -f "$M/usr/share/wayland-sessions/$s" ] || die "session entry $s missing"
	cp "$M/usr/share/wayland-sessions/$s" "$SD/$s"
done
# ... the LXQt entry through jmsc200a-desktop-session, like the automatic login
sed -i 's|^Exec=.*|Exec=/usr/local/bin/jmsc200a-desktop-session|' "$SD/lxqt-wayland.desktop"
grep -qx 'Exec=/usr/local/bin/jmsc200a-desktop-session' "$SD/lxqt-wayland.desktop" ||
	die "lxqt-wayland.desktop: Exec line not replaced"
ln -sf /usr/lib/systemd/system/greetd.service "$M/etc/systemd/system/display-manager.service"
ln -sf /usr/lib/systemd/system/graphical.target "$M/etc/systemd/system/default.target"

# new users (the installer copies /etc/skel): TV-friendly LXQt + labwc defaults
S=$M/etc/skel/.config
mkdir -p "$S/lxqt" "$S/labwc" "$S/gtk-3.0" "$S/gtk-4.0" "$S/Kvantum" "$S/mpv" "$M/etc/skel/.kodi/userdata"
cp -a "$M/usr/share/lxqt/wayland/labwc/." "$S/labwc/"
# lxqt-wayland-session 0.1.1's rc.xml binds some keys twice (labwc keeps the last one:
# Super+Enter = alacritty, Alt+Space = window menu) and to programs that are not in the
# image or do nothing on Wayland (bemenu, X11 brightness, a screen lock without a locker).
# Volume keys: wpctl on the default sink (HDMI or Bluetooth), at most 100 %.
sed -i -e '/<keybind key="W-Return">/{N;N;/alacritty/d}' \
	-e '/<keybind key="A-F3">/{N;N;/bemenu-run/d}' \
	-e '/<keybind key="A-Space">/{N;N;/client-menu/d}' \
	-e '/<keybind key="W-l">/{N;N;/lockscreen/d}' \
	-e '/<keybind key="XF86_MonBrightness\(Up\|Down\)">/{N;N;/lxqt-config-brightness/d}' \
	-e 's|command="amixer sset Master 5%-"|command="wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"|' \
	-e 's|command="amixer sset Master 5%+"|command="wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"|' \
	-e 's|command="amixer sset Master toggle"|command="wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"|' \
	"$S/labwc/rc.xml"
if grep -qE 'alacritty|bemenu-run|lockscreen|lxqt-config-brightness|amixer' "$S/labwc/rc.xml" ||
	[ "$(grep -c '<keybind key="A-Space">' "$S/labwc/rc.xml")" != 1 ]; then
	die "labwc rc.xml: key binding clean-up did not apply (lxqt-wayland-session changed?)"
fi
# TV keyboard: Super = LXQt main menu, Super+D = desktop (before the LXQt key bindings)
if grep -qE '<keybind key="(Super_L|Super_R|W-d|C-A-Delete)"' "$S/labwc/rc.xml"; then
	die "labwc rc.xml already binds Super_L/Super_R/W-d/C-A-Delete (lxqt-wayland-session changed?)"
fi
sed 's/\r$//' "$DD/labwc-tv-keybinds.xml" > "$M/tmp/labwc-tv-keybinds.xml"
awk -v f="$M/tmp/labwc-tv-keybinds.xml" '
	!done && /<keybind key="W-p">/ { while ((getline l < f) > 0) print l; done = 1 }
	{ print }' "$S/labwc/rc.xml" > "$S/labwc/rc.xml.new"
rm -f "$M/tmp/labwc-tv-keybinds.xml"
mv "$S/labwc/rc.xml.new" "$S/labwc/rc.xml"
[ "$(grep -c 'jmsc200a-lxqt-desktop menu' "$S/labwc/rc.xml")" = 2 ] &&
	[ "$(grep -c '<keybind key="W-d">' "$S/labwc/rc.xml")" = 1 ] &&
	[ "$(grep -c '<keybind key="C-A-Delete">' "$S/labwc/rc.xml")" = 1 ] ||
	die "labwc rc.xml: TV key bindings not inserted (no <keybind key=\"W-p\">?)"
crlf "$DD/labwc-autostart" "$S/labwc/autostart"
crlf "$DD/labwc-environment" "$S/labwc/environment"
# leave_confirmation: Shutdown/Reboot/Logout (menu entries, Leave dialog) ask first: on a TV
# used with a keyboard a stray Enter must not switch the box off (LXQt's default, made explicit)
printf '[General]\n__userfile__=true\ncompositor=labwc\nleave_confirmation=true\n' > "$S/lxqt/session.conf"
# lxqt-session's xscreensaver entry: xscreensaver is not in the image (nothing to start)
mkdir -p "$S/autostart"
printf '[Desktop Entry]\nType=Application\nName=XScreenSaver\nHidden=true\n' \
	> "$S/autostart/lxqt-xscreensaver-autostart.desktop"
crlf "$DD/lxqt.conf" "$S/lxqt/lxqt.conf"
crlf "$DD/kvantum.kvconfig" "$S/Kvantum/kvantum.kvconfig"
crlf "$DD/gtk-settings.ini" "$S/gtk-3.0/settings.ini"
crlf "$DD/gtk-settings.ini" "$S/gtk-4.0/settings.ini"
crlf "$MD/mpv.conf" "$S/mpv/mpv.conf"
crlf "$MD/kodi-guisettings.xml" "$M/etc/skel/.kodi/userdata/guisettings.xml"
# panel: taller, larger icons (from LXQt's default panel layout; Debian's LXQt 2.1
# ships it as /usr/share/lxqt/panel.conf, older packages as /etc/xdg/lxqt/panel.conf)
PANEL=""
for p in "$M/etc/xdg/lxqt/panel.conf" "$M/usr/share/lxqt/panel.conf"; do
	[ -f "$p" ] && { PANEL=$p; break; }
done
[ -n "$PANEL" ] || die "no LXQt default panel.conf (/etc/xdg/lxqt or /usr/share/lxqt)"
sed -e 's/^panelSize=.*/panelSize=48/' -e 's/^iconSize=.*/iconSize=32/' "$PANEL" > "$S/lxqt/panel.conf"
grep -q '^panelSize=' "$S/lxqt/panel.conf" ||
	sed -i '/^\[panel1\]/a panelSize=48\niconSize=32' "$S/lxqt/panel.conf"
grep -q '^panelSize=48' "$S/lxqt/panel.conf" || die "panel.conf: panelSize not set"
# ... without the plugins that do nothing on labwc (Desktop switcher shows "n/a": no workspace
# support in lxqt-panel's wlroots backend; Show desktop is a no-op there, Super+D does it; the
# X11 system tray skips itself on Wayland, status icons are in the status notifier), and with
# Quick Launch filled (Firefox, Kodi, file manager, terminal) instead of "Drop application icons here"
QL_APPS="/usr/share/applications/firefox.desktop /usr/local/share/applications/jmsc200a-kodi.desktop
 /usr/share/applications/pcmanfm-qt.desktop /usr/share/applications/qterminal.desktop"
for a in $QL_APPS; do [ -f "$M$a" ] || die "Quick Launch: $a not in the image"; done
# shellcheck disable=SC2086
awk -v apps="$(echo $QL_APPS)" '
	BEGIN { n = split(apps, a, " "); drop["desktopswitch"] = drop["showdesktop"] = drop["tray"] = 1 }
	/^\[/ { sec = substr($0, 2, length($0) - 2); skip = (sec in drop); if (skip) next }
	skip { next }
	sec == "panel1" && /^plugins=/ {
		m = split(substr($0, 9), p, ","); out = ""
		for (i = 1; i <= m; i++) {
			gsub(/^[ \t]+|[ \t]+$/, "", p[i])	# LXQt writes "a, b, c"
			if (p[i] != "" && !(p[i] in drop)) out = out (out == "" ? "" : ",") p[i]
		}
		print "plugins=" out; next
	}
	{ print }
	sec == "quicklaunch" && /^type=quicklaunch$/ {
		for (i = 1; i <= n; i++) print "apps\\" i "\\desktop=" a[i]
		print "apps\\size=" n
	}' "$S/lxqt/panel.conf" > "$S/lxqt/panel.conf.new"
mv "$S/lxqt/panel.conf.new" "$S/lxqt/panel.conf"
if grep -qE '^plugins=.*(desktopswitch|showdesktop|tray)|^\[(desktopswitch|showdesktop|tray)\]' "$S/lxqt/panel.conf" ||
	! grep -q '^plugins=fancymenu,' "$S/lxqt/panel.conf" ||
	[ "$(grep -c '^apps\\[0-9]*\\desktop=' "$S/lxqt/panel.conf")" != 4 ]; then
	die "panel.conf: plugin clean-up or Quick Launch did not apply (LXQt default panel changed?)"
fi
# desktop icons: Home, Trash and Computer (gvfs + udisks2); no Network, which needs gvfs-backends
# and Samba (not in the image). pcmanfm-qt reads only the user profile once ~/.config/pcmanfm-qt/lxqt
# exists, so the whole LXQt profile is copied (wallpaper and the rest unchanged)
PCM=$M/usr/share/pcmanfm-qt/lxqt/settings.conf
[ -f "$PCM" ] || die "no pcmanfm-qt LXQt profile ($PCM)"
mkdir -p "$S/pcmanfm-qt/lxqt"
sed 's/^DesktopShortcuts=.*/DesktopShortcuts=Home, Trash, Computer/' "$PCM" > "$S/pcmanfm-qt/lxqt/settings.conf"
grep -qx 'DesktopShortcuts=Home, Trash, Computer' "$S/pcmanfm-qt/lxqt/settings.conf" &&
	grep -q '^Wallpaper=' "$S/pcmanfm-qt/lxqt/settings.conf" || die "pcmanfm-qt settings: DesktopShortcuts not set"

log "clean up"
rm -f "$M/usr/sbin/policy-rc.d" "$M"/etc/ssh/ssh_host_*
: > "$M/etc/machine-id"
rm -rf "$M"/var/lib/apt/lists/* "$M"/var/cache/apt/*.bin "$M"/var/cache/apt/archives/*.deb
rm -rf "$M"/tmp/* "$M"/var/tmp/* "$M"/root/.bash_history "$M"/root/.gnupg
find "$M/var/log" -type f -delete
if find "$M" \( -name 'video_ucode.bin' -o -name '526fc4fc-*.ta' -o -name 'libwidevinecdm.so' \
	-o -name 'libfdk-aac*' -o -name 'libspa-codec-bluez5-aac.so' \) -print -quit | grep -q .; then
	die "proprietary firmware, CDM or FDK AAC in the desktop root filesystem"
fi
log "main (desktop): $(du -sh "$M" | cut -f1)"
