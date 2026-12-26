#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Offline test for the installer's root-detection logic.
# Creates a mock adb and runs install.sh --dry-run against it.
# Usage: sh test-root-detect.sh
set -eu
cd "$(dirname "$0")"
HERE=$(pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"; rm -f "$HERE/rootshell2.jar"; rm -f "$HERE"/install-log-*.txt' EXIT

pass=0; fail=0; total=0
check() {
	total=$((total + 1))
	if grep -qF "$2" "$T/out" 2>/dev/null; then
		printf 'PASS  %s\n' "$1"
		pass=$((pass + 1))
	else
		printf 'FAIL  %s  (expected: %s)\n' "$1" "$2"
		sed 's/^/      /' "$T/out"
		fail=$((fail + 1))
	fi
}

cat > "$T/adb" <<'MOCKADB'
#!/bin/sh
while [ $# -gt 0 ]; do case "$1" in -s) shift; shift ;; *) break ;; esac; done
cmd=$1; shift 2>/dev/null || true
case "$cmd" in
devices)
	echo "List of devices attached"
	printf 'MOCK1234\tdevice\n' ;;
push) ;;
shell)
	case "$*" in
	"id -u")           [ "${MOCK_DIRECT:-0}" = 1 ] && echo 0 || echo 2000 ;;
	*RootShell2*id*)   [ "${MOCK_JAR:-0}" = 1 ] && echo 0 || echo 1 ;;
	*su*id*)           [ "${MOCK_SU:-0}" = 1 ] && echo 0 || echo "" ;;
	*getprop*model*)   echo JMSC200A ;;
	*rootshell2.jar*echo*found*) [ "${MOCK_DEVICE_JAR:-0}" = 1 ] && echo found ;;
	*cp*/data/local/tmp/rootshell2.jar*) ;;
	mkdir*|chmod*)     ;;
	*)                 ;;
	esac ;;
esac
exit 0
MOCKADB
chmod +x "$T/adb"

echo "--- Root detection tests (install.sh --dry-run) ---"
echo ""

# 1. Direct root (adb as root)
MOCK_DIRECT=1 MOCK_JAR=0 MOCK_SU=0 \
  PATH="$T:$PATH" sh "$HERE/install.sh" --dry-run -s MOCK1234 > "$T/out" 2>&1 || true
check "1a: direct root detected" "adb runs as root"
check "1b: direct root mode" "root mode: direct"

# 2. rootshell2.jar auto-detected (not direct, jar works)
: > "$HERE/rootshell2.jar"
MOCK_DIRECT=0 MOCK_JAR=1 MOCK_SU=0 \
  PATH="$T:$PATH" sh "$HERE/install.sh" --dry-run -s MOCK1234 > "$T/out" 2>&1 || true
check "2a: jar auto-detected" "root through rootshell2.jar"
check "2b: jar root mode" "root mode: jar"
rm -f "$HERE/rootshell2.jar"

# 2b. rootshell2.jar on device (not on PC, not direct, jar works)
MOCK_DIRECT=0 MOCK_JAR=1 MOCK_SU=0 MOCK_DEVICE_JAR=1 \
  PATH="$T:$PATH" sh "$HERE/install.sh" --dry-run -s MOCK1234 > "$T/out" 2>&1 || true
check "2c: on-device jar detected" "root through rootshell2.jar (on device)"
check "2d: on-device jar mode" "root mode: jar"

# 2e. jar on device but broken, falls through to su
MOCK_DIRECT=0 MOCK_JAR=0 MOCK_SU=1 MOCK_DEVICE_JAR=1 \
  PATH="$T:$PATH" sh "$HERE/install.sh" --dry-run -s MOCK1234 > "$T/out" 2>&1 || true
check "2e: on-device jar broken warned" "found on device but did not provide root"
check "2f: on-device jar broken -> su" "root through su (Magisk)"

# 3. Magisk su (no jar present, not direct)
MOCK_DIRECT=0 MOCK_JAR=0 MOCK_SU=1 \
  PATH="$T:$PATH" sh "$HERE/install.sh" --dry-run -s MOCK1234 > "$T/out" 2>&1 || true
check "3a: su root detected" "root through su (Magisk)"
check "3b: su root mode" "root mode: su"

# 4. No root at all -> helpful error
MOCK_DIRECT=0 MOCK_JAR=0 MOCK_SU=0 \
  PATH="$T:$PATH" sh "$HERE/install.sh" --dry-run -s MOCK1234 > "$T/out" 2>&1 || true
check "4a: no root message" "No root access"
check "4b: option A shown" "Option A"
check "4c: option B shown" "Option B"

# 5. Jar present but broken, falls through to su
: > "$HERE/rootshell2.jar"
MOCK_DIRECT=0 MOCK_JAR=0 MOCK_SU=1 \
  PATH="$T:$PATH" sh "$HERE/install.sh" --dry-run -s MOCK1234 > "$T/out" 2>&1 || true
check "5a: broken jar warned" "did not provide root"
check "5b: fell through to su" "root through su (Magisk)"
rm -f "$HERE/rootshell2.jar"

# 6. Explicit --root-jar overrides auto-detect
: > "$T/explicit.jar"
MOCK_DIRECT=0 MOCK_JAR=1 MOCK_SU=0 \
  PATH="$T:$PATH" sh "$HERE/install.sh" --dry-run -s MOCK1234 --root-jar "$T/explicit.jar" > "$T/out" 2>&1 || true
check "6a: explicit jar used" "root through rootshell2.jar"
check "6b: explicit jar mode" "root mode: jar"

# 7. Jar present but broken, no su -> full error with both options
: > "$HERE/rootshell2.jar"
MOCK_DIRECT=0 MOCK_JAR=0 MOCK_SU=0 \
  PATH="$T:$PATH" sh "$HERE/install.sh" --dry-run -s MOCK1234 > "$T/out" 2>&1 || true
check "7a: broken jar + no su -> error" "No root access"
check "7b: jar warned before error" "did not provide root"
rm -f "$HERE/rootshell2.jar"

echo ""
echo "Results: $pass passed, $fail failed, $total total"
[ $fail = 0 ]
