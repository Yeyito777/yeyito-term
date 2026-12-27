#!/bin/sh
# Use the normal tick budget for both a log and one soft-wrapped record.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
d=$(mktemp -d)
trap 'rm -r "$d"' EXIT
sh "$here/../prog.sh" "$d" "$here/yank.cbang"
"$cbang" build "$d"
run() {
    HOME="$d" CBANG_BUDGET=20000000 "$cbang" --headless --fps 0 --ticks 32 "$d" "$@" > "$d/log" 2>&1 || { cat "$d/log"; exit 1; }
    grep 'history yank passed' "$d/log" || { cat "$d/log"; exit 1; }
}
run
run -- wrapped
run -- wrapped utf8
run -- wrapped utf8 four
run -- wrapped utf8 four exact
