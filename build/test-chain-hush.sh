#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Run the generated boot chain (linux_boot + mainline_boot from jmsc200a-env native) in a
# sandbox U-Boot with the old hush parser, the shell of the box's vendor U-Boot. Storage,
# device tree and bootm are replaced by printouts; everything else (ladder, setenv, test,
# variable expansion and the re-parse of expanded values) is U-Boot's own code.
#   test-chain-hush.sh SANDBOX_U_BOOT ENV_DUMP.img BLKDEVPARTS.txt
# SANDBOX_U_BOOT: mainline U-Boot built with sandbox_defconfig + HUSH_OLD_PARSER (no box).
# Checks: the main system gets linux_args, the rescue system never does, no linux_args gives
# exactly the beta3 command line, and values that jmsc200a-env refuses (';', '$', quotes,
# too many words) cannot run a command: at worst the main system starts without them.
set -euo pipefail
UB=$1; ENV=$2; PARTS=$3
REPO=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
gcc -O2 -Wall -Wextra -Werror -std=gnu11 -o "$T/env" "$REPO/tools/jmsc200a-env/jmsc200a-env.c"
"$T/env" native "$ENV" "$T/new.img" "$PARTS" --tries 0 >/dev/null
python3 -I "$REPO/tools/env-reference/mknative_env.py" "$ENV" "$T/b3.img" --ml-parts "$PARTS" --beta3-chain >/dev/null
g() { "$T/env" get "$1" "$2"; }
for v in ml_args ml_parts linux_boot mainline_boot; do
	case "$(g "$T/new.img" "$v")" in *"'"*) echo "unexpected quote in $v"; exit 1 ;; esac
done
# chain text -> sandbox version: no storage, no device tree; instead of booting, bootargs are
# exported to a host file (the console would cut lines over 1 KiB; the box's line is longer)
stub() {
	sed -e 's/store read /echo store read /g' -e 's/fdt addr \${dtb_mem_addr}/echo fdt/g' \
		-e "s|bootm \${loadaddr_kernel}|echo BOOTM; env export -t 0x100000 bootargs; save hostfs - 0x100000 $T/ba \${filesize}|g" \
		-e 's/saveenv/echo SAVEENV/g'
}
pass=0; fail=0
ok() { echo "PASS  $1"; pass=$((pass + 1)); }
no() { echo "FAIL  $1"; echo "$2" | sed 's/^/      /' | tail -8; fail=$((fail + 1)); }
# one sandbox run: CHAIN_IMG, then U-Boot commands; prints the run's output after the setup
run() {
	img=$1; shift
	{
		echo "setenv ml_args '$(g "$T/new.img" ml_args)'"
		echo "setenv ml_parts '$(g "$T/new.img" ml_parts)'"
		echo "setenv mac 00:11:22:33:44:55; setenv dtb_mem_addr 0x1000000; setenv loadaddr_kernel 0x3080000"
		echo "setenv common_dtb_load 'echo VENDOR_DTB'; setenv storeargs 'echo STOREARGS'"
		echo "setenv linux_boot '$(g "$img" linux_boot | stub)'"
		echo "setenv mainline_boot '$(g "$img" mainline_boot | stub)'"
		echo "setenv linux_tries; setenv linux_root; setenv linux_next; setenv linux_args; setenv bootargs"
		# values with shell characters come from a file, stored as they would be in the env
		if [ -f "$T/vars" ]; then
			echo "load hostfs - 0x200000 $T/vars"
			echo "env import -t 0x200000 \${filesize}"
		fi
		echo "echo ==RUN=="
		printf '%s\n' "$@"
		echo "echo ==END=="
	} > "$T/cmds"
	rm -f "$T/ba"
	"$UB" -c "$(cat "$T/cmds")" 2>&1 | tr -d '\r' | sed -n '/^==RUN==$/,$p' | grep -v 'bytes written in'
	[ ! -f "$T/ba" ] || tr -d '\0' < "$T/ba"
	echo "==DONE=="
}
base_main="$(g "$T/new.img" ml_args) $(g "$T/new.img" ml_parts) mac=00:11:22:33:44:55 jboot="
P='meson_gx_mmc.no_hs400=1 quiet loglevel=4'
"$T/env" args-check "$P" || { echo "sample parameters refused"; exit 1; }

out=$(run "$T/new.img" "setenv linux_args '$P'" "run linux_boot")
case "$out" in *"bootargs=$base_main"*" linux_tries=1 $P"$'\n'*) ok "main system, current kernel (tries 0->1): parameters at the end" ;; *) no "main 1" "$out" ;; esac
out=$(run "$T/new.img" "setenv linux_tries 2" "setenv linux_args '$P'" "run linux_boot")
case "$out" in *"store read "*" 0x0 "*"linux_tries=3 $P"$'\n'*) ok "main system, fallback kernel (tries 2->3): parameters at the end" ;; *) no "main 3" "$out" ;; esac
out=$(run "$T/new.img" "setenv linux_tries 3" "setenv linux_args '$P'" "run linux_boot")
case "$out" in *"bootargs="*"jroot=cache jboot="*"linux_tries=4"$'\n'*) ok "rescue system (tries 3->4): no parameters" ;; *) no "rescue" "$out" ;; esac
case "$out" in *no_hs400*) no "rescue system got the parameters" "$out" ;; *) ok "rescue system: linux_args absent from bootargs" ;; esac
out=$(run "$T/new.img" "setenv linux_next rescue" "setenv linux_args '$P'" "run linux_boot")
case "$out" in *"jroot=cache"*no_hs400*) no "linux_next=rescue got the parameters" "$out" ;; *"jroot=cache"*) ok "one-shot rescue (linux_next=rescue): no parameters" ;; *) no "linux_next" "$out" ;; esac
out=$(run "$T/new.img" "setenv linux_tries 4" "setenv linux_args '$P'" "run linux_boot")
case "$out" in *"failed 3x plus rescue"*) ok "tries 4: Android, unchanged" ;; *) no "tries 4" "$out" ;; esac

# no parameters: exactly the beta3 command line, for every rung
for tr in 0 1 2 3; do
	a=$(run "$T/new.img" "setenv linux_tries $tr" "run linux_boot" | grep '^bootargs=')
	b=$(run "$T/b3.img" "setenv linux_tries $tr" "run linux_boot" | grep '^bootargs=')
	if [ -n "$a" ] && [ "$a" = "$b" ]; then ok "no linux_args, tries $tr: command line identical to beta3"; else no "identical $tr" "$a
$b"; fi
done

# values jmsc200a-env refuses, set directly in U-Boot: no command may run
# Expected for each: no command runs, the main system starts with the standard line followed by
# the text, or (hush syntax error in the re-parse, e.g. an open quote) with the standard line
# alone; the rescue rung starts normally.
inj() { # NAME VALUE
	printf 'linux_args=%s\n' "$2" > "$T/vars"
	out=$(run "$T/new.img" "run linux_boot")
	resc=$(run "$T/new.img" "setenv linux_tries 3" "run linux_boot")
	rm -f "$T/vars"
	if printf '%s\n' "$out" | grep -qx 'INJECTED'; then no "$1: a command ran" "$out"; return; fi
	bl=$(printf '%s\n' "$out" | grep '^bootargs=' || true)
	case "$out" in *"syntax error"*) se=" (hush: syntax error, setenv skipped)" ;; *) se= ;; esac
	case "$out:$bl" in
	*"==END=="*:"bootargs=$base_main"*) ok "$1: no command ran, main system starts; appended: '${bl##*linux_tries=1}'$se" ;;
	*) no "$1: unexpected result" "$out" ;;
	esac
	case "$resc" in *"bootargs="*"jroot=cache"*"linux_tries=4"$'\n'*) ok "$1: rescue rung unaffected" ;; *) no "$1: rescue rung" "$resc" ;; esac
	"$T/env" args-check "$2" 2>/dev/null && no "$1: jmsc200a-env accepts it" "" || ok "$1: refused by jmsc200a-env args-check"
}
inj "semicolon" 'a;echo INJECTED'
inj "semicolon + space" 'a; echo INJECTED'
inj "variable" '${ml_args}'
inj "command substitution" '$(echo INJECTED)'
inj "and-list" 'a && echo INJECTED'
inj "or-list" 'a || echo INJECTED'
inj "pipe" 'a | echo INJECTED'
inj "single quote" "a'b"
inj "single quote, closing" "x' ; echo INJECTED ; '"
inj "double quote" 'a"b'
inj "backslash" 'a\;echo INJECTED'
inj "comment" '#x'
inj "shell words" 'fi; echo INJECTED; if test 1 = 1; then'
inj "braces" '{echo INJECTED}'
many=$(for i in $(seq 1 60); do printf 'p%d=1 ' "$i"; done); many=${many% }
out=$(run "$T/new.img" "setenv linux_args '$many'" "run linux_boot")
case "$out" in *"bootargs=$base_main"*"linux_tries=1"$'\n'*) ok "60 words (over U-Boot's argument limit): main system starts with the standard line" ;; *) no "many words" "$out" ;; esac
"$T/env" args-check "$many" 2>/dev/null && no "60 words accepted by jmsc200a-env" "" || ok "60 words refused by jmsc200a-env (at most 32)"
max=$(for i in $(seq 1 32); do printf 'p%d=1 ' "$i"; done); max=${max% }
out=$(run "$T/new.img" "setenv linux_args '$max'" "run linux_boot")
case "$out" in *"linux_tries=1 $max"$'\n'*) ok "32 words (the limit): all passed" ;; *) no "32 words" "$out" ;; esac

echo ""
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
