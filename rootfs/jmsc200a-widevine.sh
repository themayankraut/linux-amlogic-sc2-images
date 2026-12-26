#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Opt-in: Widevine (L3, "software secure") for web browsers on the box.
# Nothing of Widevine is shipped in the JMSC200A images: Google's license
# allows fetching the CDM but not redistributing it. This tool asks Google's
# component update service (update.googleapis.com, the channel Chromium-based
# browsers use) for the current linux_arm64 CDM, downloads it from Google,
# checks the sha256 Google states, shows Google's license and installs the
# unmodified CDM after the user has accepted it.
#
#   jmsc200a-widevine install [--yes]   install or update (/opt/widevine)
#   jmsc200a-widevine remove
#   jmsc200a-widevine status
#
# Browsers: Brave (optional extra, "jmsc200a-browser brave") finds it in its
# installation directory; then switch Widevine on in brave://settings/extensions.
# Firefox for Linux arm64 is built without Widevine support so far (Mozilla
# bug 1612995, Firefox 162); the Firefox side is prepared and works once
# Mozilla enables it. Widevine L3 on Linux: usually up to 720p (service dependent).
# Requirements met by the box: native linux_arm64 CDM since July 2026
# (64 KiB aligned segments, loads with 4 KiB pages), glibc >= 2.36.
set -eu
PATH=/usr/local/sbin:/usr/sbin:/sbin:/usr/local/bin:/usr/bin:/bin
UPDATE_URL=https://update.googleapis.com/service/update2/json
APPID=oimompecagnajdejgnnjijobebaeigek		# Widevine CDM component
DEST=/opt/widevine
BRAVE_LINK=/opt/brave.com/brave/WidevineCdm
ENVD=/etc/environment.d/50-jmsc200a-widevine.conf
PROFD=/etc/profile.d/jmsc200a-widevine.sh

die() { echo "jmsc200a-widevine: $*" >&2; exit 1; }
YES=0
for a in "$@"; do [ "$a" = --yes ] && YES=1; done
need_root() { [ "$(id -u)" = 0 ] || die "run as root: sudo jmsc200a-widevine $1"; }

cmd_install() {
	need_root install
	[ "$(uname -m)" = aarch64 ] || die "this is for arm64 (aarch64) systems"
	gv=$(ldd --version 2>/dev/null | head -n 1 | awk '{print $NF}')
	printf '2.36\n%s\n' "$gv" | sort -CV || die "glibc $gv is too old (Widevine needs 2.36 or newer)"
	command -v python3 >/dev/null || die "python3 missing: sudo apt install python3"
	t=$(mktemp -d /tmp/jmsc200a-widevine.XXXXXX)
	trap 'rm -rf "$t"' EXIT
	echo "Asking Google's component update service for the current Widevine CDM (linux arm64)..."
	cat > "$t/req.json" <<-EOF
	{"request":{"@os":"linux","@updater":"chromium","acceptformat":"crx3","protocol":"3.1",
	 "arch":"arm64","nacl_arch":"arm64","os":{"arch":"aarch64","platform":"Linux"},
	 "prodversion":"150.0.0.0","updaterversion":"150.0.0.0",
	 "app":[{"appid":"$APPID","enabled":true,"updatecheck":{},"version":"0.0.0.0"}]}}
	EOF
	curl -fsS --retry 2 -H 'Content-Type: application/json' -H "X-Goog-Update-AppId: $APPID" \
		-H 'X-Goog-Update-Updater: chromium-150.0.0.0' --data @"$t/req.json" "$UPDATE_URL" -o "$t/resp" ||
		die "the update service did not answer"
	# answer: ")]}'" line, then JSON with https codebases, file name, size and sha256
	python3 -I - "$t/resp" > "$t/info" <<-'EOF'
	import json, sys
	raw = open(sys.argv[1]).read()
	app = json.loads(raw[raw.index("{"):])["response"]["app"][0]
	uc = app["updatecheck"]
	if uc.get("status") != "ok":
	    sys.exit("update service: %s" % uc.get("status"))
	base = [u["codebase"] for u in uc["urls"]["url"] if u["codebase"].startswith("https://")][0]
	pkg = uc["manifest"]["packages"]["package"][0]
	if "linux_arm64" not in pkg["name"]:
	    sys.exit("unexpected package %s" % pkg["name"])
	print(uc["manifest"]["version"], base + pkg["name"], pkg["hash_sha256"], pkg["size"])
	EOF
	read -r ver url sha size < "$t/info"
	case "$url" in https://*.google.com/*|https://*.gvt1.com/*) ;; *) die "unexpected download host: $url" ;; esac
	echo "Downloading Widevine $ver ($((size / 1048576)) MB) from Google..."
	curl -fsSL --retry 2 "$url" -o "$t/cdm.crx3" || die "download failed"
	echo "$sha  $t/cdm.crx3" | sha256sum -c --quiet - || die "sha256 does not match Google's answer"
	# a CRX3 file is a signed header followed by a ZIP archive
	mkdir "$t/x"
	python3 -I -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$t/cdm.crx3" "$t/x"
	so=$t/x/_platform_specific/linux_arm64/libwidevinecdm.so
	if [ ! -f "$so" ] || [ ! -f "$t/x/manifest.json" ]; then die "no linux_arm64 CDM in the package"; fi
	echo "Widevine is proprietary software by Google. Its license follows."
	echo "======================================================================"
	cat "$t/x/LICENSE" 2>/dev/null || echo "(no license file in the package)"
	echo "======================================================================"
	if [ $YES = 0 ]; then
		printf 'Type "yes" to accept the license and install: '
		read -r ans
		[ "$ans" = yes ] || die "cancelled"
	fi
	rm -rf "$DEST.new"; mkdir -p "$DEST.new/WidevineCdm"
	cp -a "$t/x/manifest.json" "$t/x/_platform_specific" "$DEST.new/WidevineCdm/"
	[ ! -f "$t/x/LICENSE" ] || cp -a "$t/x/LICENSE" "$DEST.new/WidevineCdm/"
	chmod 755 "$DEST.new/WidevineCdm/_platform_specific/linux_arm64/libwidevinecdm.so"
	# Firefox's GMP layout: one directory with the library and its manifest
	mkdir -p "$DEST.new/gmp-widevinecdm/system-installed"
	ln -s ../../WidevineCdm/manifest.json "$DEST.new/gmp-widevinecdm/system-installed/manifest.json"
	ln -s ../../WidevineCdm/_platform_specific/linux_arm64/libwidevinecdm.so \
		"$DEST.new/gmp-widevinecdm/system-installed/libwidevinecdm.so"
	echo "Widevine $ver (sha256 $sha), installed $(date -u +%F)" > "$DEST.new/VERSION"
	rm -rf "$DEST"; mv "$DEST.new" "$DEST"
	# Brave (Debian package from Brave's repository) looks next to itself
	[ ! -d /opt/brave.com/brave ] || ln -sfn "$DEST/WidevineCdm" "$BRAVE_LINK"
	# Firefox: the GMP path (preferences are in the image's Firefox policy);
	# effective once Firefox for arm64 is built with Widevine
	mkdir -p /etc/environment.d /etc/profile.d
	echo "MOZ_GMP_PATH=$DEST/gmp-widevinecdm/system-installed" > "$ENVD"
	echo "export MOZ_GMP_PATH=$DEST/gmp-widevinecdm/system-installed" > "$PROFD"
	echo "Widevine $ver installed in $DEST."
	if [ -d /opt/brave.com/brave ]; then
		echo "Brave: restart it, then switch on Widevine in brave://settings/extensions."
	else
		echo "Brave is not installed (sudo jmsc200a-browser brave); run this again afterwards."
	fi
	echo "Firefox for Linux arm64 has no Widevine support yet (Mozilla bug 1612995); prepared for it."
	echo "Updates: run 'sudo jmsc200a-widevine install' again now and then."
}

cmd_remove() {
	need_root remove
	[ ! -L "$BRAVE_LINK" ] || rm -f "$BRAVE_LINK"
	rm -rf "$DEST" "$ENVD" "$PROFD"
	echo "Widevine removed."
}

cmd_status() {
	if [ -f "$DEST/VERSION" ]; then echo "installed: $(cat "$DEST/VERSION")"; else echo "installed: no"; fi
	[ ! -L "$BRAVE_LINK" ] || echo "Brave: $BRAVE_LINK -> $(readlink "$BRAVE_LINK")"
	echo "page size $(getconf PAGESIZE), glibc $(ldd --version | head -n 1 | awk '{print $NF}')"
}

case "${1:-}" in
install) cmd_install ;;
remove) cmd_remove ;;
status) cmd_status ;;
*) sed -n '3,22p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
