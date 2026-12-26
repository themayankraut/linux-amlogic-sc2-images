#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Install a web browser from its vendor's own Debian repository, with the
# repository signing key pinned by fingerprint (a key that does not match is
# refused). Used by the desktop image build (Firefox) and by users (Brave).
#
#   jmsc200a-browser firefox [--yes]   Mozilla's Firefox (packages.mozilla.org)
#   jmsc200a-browser brave [--yes]     Brave (brave-browser-apt-release.s3.brave.com)
#   jmsc200a-browser firefox-sandbox on|off|status
#       on:  Firefox keeps its media (RDD) sandbox; video is decoded in software
#       off: RDD sandbox off, hardware video decoding (desktop image default);
#            see /etc/environment.d/51-jmsc200a-firefox-rdd.conf. Log in again after a change.
#
# Both decode video in hardware through VA-API (libva-v4l2-request;
# LIBVA_DRIVER_NAME is set in /etc/environment.d by the desktop image).
# Widevine (DRM) is a separate opt-in: sudo jmsc200a-widevine install.
set -eu
PATH=/usr/local/sbin:/usr/sbin:/sbin:/usr/local/bin:/usr/bin:/bin
MOZ_URL=https://packages.mozilla.org/apt
MOZ_KEY=https://packages.mozilla.org/apt/repo-signing-key.gpg
MOZ_FPRS="35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3"
BRAVE_URL=https://brave-browser-apt-release.s3.brave.com/
BRAVE_KEY=https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg
BRAVE_FPRS="DBF1A116C220B8C7164F98230686B78420038257 47D32A74E9A9E013A4B4926C68D513D36A73CD96 B2A3DCA350E67256740DF904DE4EC67BE4B0DCA0"
# Chromium switches for VA-API on Wayland (Brave reads no flags file on Debian)
BRAVE_FLAGS="--ozone-platform=wayland --enable-features=AcceleratedVideoDecodeLinuxGL,AcceleratedVideoDecodeLinuxZeroCopyGL,VaapiIgnoreDriverChecks"

RDD_ENV=/etc/environment.d/51-jmsc200a-firefox-rdd.conf
RDD_PROF=/etc/profile.d/jmsc200a-firefox-rdd.sh

die() { echo "jmsc200a-browser: $*" >&2; exit 1; }
YES=0
for a in "$@"; do [ "$a" = --yes ] && YES=1; done
if [ "${1:-}" = firefox-sandbox ] && [ "${2:-status}" = status ]; then
	if [ -f "$RDD_ENV" ]; then
		echo "Firefox RDD sandbox: off (hardware video decoding)"
	else
		echo "Firefox RDD sandbox: on (software video decoding)"
	fi
	exit 0
fi
[ "$(id -u)" = 0 ] || die "run as root: sudo jmsc200a-browser ${1:-}"
case "${1:-}" in firefox|brave) command -v gpg >/dev/null || die "gpg missing: sudo apt install gpg" ;; esac

# fetch_key URL KEYRING "FPR..." - every primary key in the file must be pinned
fetch_key() {
	t=$(mktemp -d)
	curl -fsSL "$1" -o "$t/key" || { rm -rf "$t"; die "cannot download $1"; }
	fprs=$(gpg --batch --homedir "$t" --show-keys --with-colons "$t/key" 2>/dev/null |
		awk -F: '$1=="pub"{p=1;next} $1=="fpr"&&p{print $10;p=0}')
	[ -n "$fprs" ] || { rm -rf "$t"; die "no keys in $1"; }
	for f in $fprs; do
		case " $3 " in *" $f "*) ;; *) rm -rf "$t"; die "unexpected signing key $f in $1" ;; esac
	done
	# keyring for apt's signed-by without importing (gpg --import needs gpg-agent, which the
	# images do not install): ASCII armour -> binary, a binary keyring as it is
	if grep -q 'BEGIN PGP PUBLIC KEY BLOCK' "$t/key"; then
		gpg --batch --yes --dearmor -o "$t/keyring" "$t/key" || { rm -rf "$t"; die "cannot convert $1"; }
	else
		cp "$t/key" "$t/keyring"
	fi
	mkdir -p "$(dirname "$2")"
	install -m 644 "$t/keyring" "$2"
	rm -rf "$t"
}
confirm() {
	[ $YES = 1 ] && return 0
	printf '%s Type "yes" to continue: ' "$1"; read -r ans; [ "$ans" = yes ] || die "cancelled"
}

case "${1:-}" in
firefox)
	confirm "Firefox from Mozilla's repository ($MOZ_URL)."
	fetch_key "$MOZ_KEY" /etc/apt/keyrings/packages.mozilla.org.gpg "$MOZ_FPRS"
	echo "deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.gpg] $MOZ_URL mozilla main" \
		> /etc/apt/sources.list.d/mozilla.list
	# Mozilla's Firefox, never Debian's firefox-esr in parallel
	cat > /etc/apt/preferences.d/mozilla <<-'EOF'
	Package: firefox firefox-l10n-*
	Pin: origin packages.mozilla.org
	Pin-Priority: 1000

	Package: firefox-esr
	Pin: release *
	Pin-Priority: -1
	EOF
	apt-get update -q
	apt-get install -y firefox
	echo "Firefox installed; Mozilla updates it through apt."
	;;
brave)
	confirm "Brave from Brave's repository ($BRAVE_URL). Brave is a Chromium-based browser by Brave Software."
	fetch_key "$BRAVE_KEY" /etc/apt/keyrings/brave-browser-archive-keyring.gpg "$BRAVE_FPRS"
	echo "deb [arch=arm64 signed-by=/etc/apt/keyrings/brave-browser-archive-keyring.gpg] $BRAVE_URL stable main" \
		> /etc/apt/sources.list.d/brave-browser-release.list
	apt-get update -q
	apt-get install -y brave-browser
	# menu entry with the VA-API switches (/usr/local/share comes first in XDG_DATA_DIRS)
	src=/usr/share/applications/brave-browser.desktop
	if [ -f "$src" ]; then
		mkdir -p /usr/local/share/applications
		sed "s|^Exec=\\(/usr/bin/brave-browser-stable\\)|Exec=\\1 $BRAVE_FLAGS|" "$src" \
			> /usr/local/share/applications/brave-browser.desktop
	fi
	[ ! -d /opt/widevine/WidevineCdm ] || ln -sfn /opt/widevine/WidevineCdm /opt/brave.com/brave/WidevineCdm
	echo "Brave installed. Hardware decoding: brave://gpu (Video Decode), brave://media-internals."
	echo "DRM: sudo jmsc200a-widevine install, then brave://settings/extensions > Widevine."
	;;
firefox-sandbox)
	case "${2:-}" in
	on)
		rm -f "$RDD_ENV" "$RDD_PROF"
		echo "Firefox RDD sandbox on: video decoding in software. Log out and in again." ;;
	off)
		mkdir -p /etc/environment.d /etc/profile.d
		cat > "$RDD_ENV" <<-'EOF'
		# Firefox RDD sandbox off for hardware video decoding (Mozilla bug 2080696):
		# a flaw in Firefox's video decoding code is no longer contained by that
		# sandbox. Undo: sudo jmsc200a-browser firefox-sandbox on
		MOZ_DISABLE_RDD_SANDBOX=1
		EOF
		echo 'export MOZ_DISABLE_RDD_SANDBOX=1' > "$RDD_PROF"
		echo "Firefox RDD sandbox off: hardware video decoding. Log out and in again." ;;
	*) die "usage: jmsc200a-browser firefox-sandbox on|off|status" ;;
	esac
	;;
*)
	sed -n '3,17p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
