#!/usr/bin/env bash
# Linux: an app with modifier reports on (mode 7778) gets Shift+mouse and a
# report when Shift changes with the pointer still; Super+mouse then stays with
# st. Without the mode, Shift+mouse is st's own and nothing is reported.
# Runs st in a nested X environment (xenv).
set -euo pipefail

repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
st_bin=${ST_BIN:-"$repo/st"}
env_name="st-shift-mouse-$$"
tmpdir=$(mktemp -d /tmp/st-shift-mouse.XXXXXX)

cleanup() {
	set +e
	if [[ -n "${st_pid:-}" ]]; then
		kill "$st_pid" 2>/dev/null
		wait "$st_pid" 2>/dev/null
	fi
	xenv stop "$env_name" >/dev/null 2>&1
	rm -rf "$tmpdir"
}
trap cleanup EXIT

for tool in xenv python3 xdotool; do
	command -v $tool >/dev/null 2>&1 || { echo "SKIP: $tool missing"; exit 0; }
done

xenv start "$env_name" >/dev/null
DISPLAY=$(xenv display -e "$env_name")
export DISPLAY

cat >"$tmpdir/child.py" <<'PY'
import os, select, sys, tty
log, modefile = sys.argv[1:3]
tty.setraw(0)
os.write(1, b"\033[?1003h\033[?1006h\033[c")
on = False
out = open(log, "wb", buffering=0)
while True:
    if os.path.exists(modefile) and not on:
        on = True
        os.write(1, b"\033[?7778h")
        # Answered only once the mode is set.
        os.write(1, b"\033[?7778$p")
    if select.select([0], [], [], 0.05)[0]:
        out.write(os.read(0, 65536))
PY

"$st_bin" -T "$env_name" -e python3 "$tmpdir/child.py" "$tmpdir/log" "$tmpdir/mode" \
	>"$tmpdir/st.log" 2>&1 &
st_pid=$!

fail() { echo "FAIL: $*"; echo "app got: $(cat -v "$tmpdir/log" 2>/dev/null)"; exit 1; }
# has PATTERN WHAT: the app gets PATTERN (a regular expression) within 3 s.
has() {
	for _ in $(seq 1 120); do
		LC_ALL=C grep -qaE "$1" "$tmpdir/log" && return
		sleep 0.025
	done
	fail "$2"
}
clear_log() { sleep 0.2; : >"$tmpdir/log"; }
# The log is opened without O_APPEND: leading NULs after clearing are harmless.

for _ in $(seq 1 200); do
	[[ -e "$tmpdir/log" ]] && win=$(xdotool search --name "$env_name" 2>/dev/null | head -1) \
		&& [[ -n "$win" ]] && break
	sleep 0.025
done
[[ -n "${win:-}" ]] || fail "st window never appeared"
at() { xdotool mousemove --window "$win" "$1" "$2"; }
esc=$'\033'

has "$esc\\[\\?[0-9;]+c" "st answers"; sleep 0.1
at 100 100; sleep 0.1; at 200 150
has "$esc\\[<35;" "plain motion reaches the app"

clear_log
xdotool keydown shift; at 260 200; xdotool click 1; xdotool keyup shift
sleep 0.3
! LC_ALL=C grep -qaE "$esc\\[(<|\\?7778)" "$tmpdir/log" || fail "without the mode, Shift+mouse is st's own"

touch "$tmpdir/mode"
has "$esc\\[\\?7778;1\\\$y" "the mode turns on"
clear_log
xdotool keydown shift
has "$esc\\[\\?7778;1;[0-9]+;[0-9]+~" "Shift down is reported with the pointer still"
at 320 240
has "$esc\\[<39;" "Shift+motion reaches the app"
xdotool click 1
has "$esc\\[<4;[0-9;]+M" "Shift+click reaches the app"
xdotool keyup shift
has "$esc\\[\\?7778;0;[0-9]+;[0-9]+~" "Shift up is reported"
[[ $(LC_ALL=C grep -aoE "$esc\\[\\?7778;[0-9;]+~" "$tmpdir/log" | wc -l) == 2 ]] ||
	fail "one report per change"

# The reported cell is the one a mouse report names.
cell=$(LC_ALL=C grep -aoE "7778;0;[0-9]+;[0-9]+" "$tmpdir/log" | cut -d';' -f3-)
LC_ALL=C grep -qa "<4;${cell}M" "$tmpdir/log" || fail "the report names the pointer's cell"

clear_log
xdotool keydown super; at 200 150; xdotool click 1; xdotool keyup super
sleep 0.3
! LC_ALL=C grep -qaE "$esc\\[(<|\\?7778)" "$tmpdir/log" || fail "Super+mouse stays with st"

kill -0 "$st_pid" 2>/dev/null || fail "st exited"
echo "test_shift_mouse: ok"
