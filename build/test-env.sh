#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Check that jmsc200a-env native (C) and tools/env-reference/mknative_env.py
# build byte-identical env images from the same box env, for every tries value; that
# upgrade-chain turns the beta3 chain into exactly that chain; chain lengths; the rescue
# system's path skips linux_args; and that linux_args values U-Boot's shell could act on are
# refused (full lists: test-kernel-args.sh; U-Boot itself: test-chain-hush.sh).
#   test-env.sh ENV_DUMP.img BLKDEVPARTS.txt
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
ENV=$1; PARTS=$2
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
gcc -O2 -Wall -Wextra -Werror -std=gnu11 -o "$T/env" "$REPO/tools/jmsc200a-env/jmsc200a-env.c"
fail=0
for tries in 0 1 2 3; do
	"$T/env" native "$ENV" "$T/c.img" "$PARTS" --tries $tries >/dev/null
	python3 "$REPO/tools/env-reference/mknative_env.py" "$ENV" "$T/py.img" --ml-parts "$PARTS" --tries $tries >/dev/null
	"$T/env" check "$T/c.img" | grep -q 'verdict: SAFE' || { echo "tries=$tries: C image not SAFE"; fail=1; }
	if cmp -s "$T/c.img" "$T/py.img"; then echo "tries=$tries: identical"; else echo "tries=$tries: DIFFER"; fail=1; fi
done
# beta3 installations: the reference's beta3 chain, upgraded by the C tool = the current chain
python3 "$REPO/tools/env-reference/mknative_env.py" "$ENV" "$T/b3.img" --ml-parts "$PARTS" --beta3-chain >/dev/null
"$T/env" upgrade-chain "$T/b3.img" >/dev/null || { echo "upgrade-chain failed"; fail=1; }
mb=$("$T/env" get "$T/c.img" mainline_boot)
[ "$("$T/env" get "$T/b3.img" mainline_boot)" = "$mb" ] && echo "upgrade-chain: identical chain" || { echo "upgrade-chain: DIFFER"; fail=1; }
# lengths: mainline_boot stays below linux_boot, the longest chain variable that boots today
lb=$("$T/env" get "$T/c.img" linux_boot)
echo "chain lengths: linux_boot ${#lb}, mainline_boot ${#mb} (beta3: 578)"
[ "${#mb}" -lt "${#lb}" ] || { echo "mainline_boot longer than linux_boot"; fail=1; }
# rescue path: the only use of linux_args sits behind the main-system test (linux_root empty)
step='if test "x${linux_root}" = "x"; then setenv bootargs ${bootargs} ${linux_args}; fi; bootm ${loadaddr_kernel};'
[ "$(grep -o 'linux_args' <<< "$mb" | wc -l)" = 1 ] && [[ $mb == *"$step"* ]] &&
	echo "rescue path: linux_args only for an empty linux_root" || { echo "linux_args step wrong"; fail=1; }
for v in 'a;reset' '${x}' $'quiet\nboot' 'a b;c' "a'b" 'a"b' 'a\b' 'root=/dev/sda1' 'init=/bin/sh' \
	'console=ttyS1' 'panic=0' 'jshell=1' 'linux_tries=1' 'blkdevparts=x'; do
	if "$T/env" args-check "$v" 2>/dev/null; then echo "args-check accepted: $v"; fail=1; fi
done
"$T/env" args-check 'meson_gx_mmc.no_hs400=1 quiet' || { echo "args-check refused a valid value"; fail=1; }
echo "args-check: injection and reserved parameters refused"
[ $fail = 0 ] && echo "PASS" || { echo "FAIL"; exit 1; }
