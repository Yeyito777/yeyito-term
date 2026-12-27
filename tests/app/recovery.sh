#!/bin/sh
# A failed launch or write must leave the previous session recoverable.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
sh "$here/../prog.sh" "$d" "$here/recovery.cbang"
sed 's/^void ttynew(/void unused_ttynew(/' "$d/changeable/core/tty.cbang" > "$d/tty"
mv "$d/tty" "$d/changeable/core/tty.cbang"
"$cbang" build "$d"
run() { HOME="$d" "$cbang" --headless --fps 0 --ticks 3 "$d" -- "$@"; }
cd "$d/data"
restart() {
    set -- $(cat restart)
    test "$1" = st
    shift
    run "$@" > "$d/restart.log" 2>&1 || { cat "$d/restart.log"; exit 1; }
    grep -q "restart checked" "$d/restart.log"
}
# No source to fall back on. A failed history write must still leave the screen.
mkdir st-next.h0
run fresh
rmdir st-next.h0
test -s st-next.save
run screen > "$d/log" 2>&1
grep -q "screen checked" "$d/log"
mv st-next.save "$d/fresh.save"
for mode in shared alternate; do
    run "$mode"
    run screen > "$d/log" 2>&1 || { cat "$d/log"; exit 1; }
    grep -q "screen checked" "$d/log"
    mv st-next.save "$d/$mode.save"
    mv st-next.h0 "$d/$mode.h0"
done
run seed
cp st-old.h0 "$d/history"
status=0
run launch > "$d/log" 2>&1 || status=$?
test "$status" = 1
grep -q 'the program cannot be started' "$d/log"
test -s st-old.save
test -s st-old.h0
test -z "$(find . -name 'copy-*')"
# Enough to restore, but too little budget to write the history on close.
CBANG_BUDGET=950000 run budget > "$d/log" 2>&1
grep -q "save checked" "$d/log"
test ! -e st-next.save
for part in h0 save; do
    mkdir "st-next.$part"
    run "$part" > "$d/log" 2>&1
    grep -q "save checked" "$d/log"
    rmdir "st-next.$part"
    test ! -e st-next.save
    test -s st-old.save
    test -s st-old.h0
    restart
done
test ! -e st-end.save
run success > "$d/log" 2>&1
grep -q "save checked" "$d/log"
test -s st-next.save
cmp st-next.h0 "$d/history"
test ! -e st-old.save
test ! -e st-old.h0
restart
