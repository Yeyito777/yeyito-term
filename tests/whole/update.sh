#!/bin/sh
# Apply edited defaults to a terminal with a private pty. No display needed.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
d=$(mktemp -d)
export CBANG_TEST_SPARE=1
trap 'for i in 1 2; do "$cbang" quit "$d@$i" >/dev/null 2>&1 || :; done; rm -rf "$d"' EXIT
sh "$here/../prog.sh" "$d" "$here/update.cbang"
"$cbang" build "$d"
run() { timeout 90 "$cbang" --headless --many "$@" --allow pty,files "$d" -- -e /bin/cat; }
run >"$d/out" 2>"$d/log" & p=$!
run --spare-waits >"$d/ahead" 2>"$d/log2" & q=$!
n=0
until [ -s "$d/data/ready" ] && [ -s "$d/data/waiting" ]; do
    n=$((n+1))
    [ "$n" -lt 200 ] || { cat "$d/log" "$d/log2"; exit 1; }
    sleep 0.05
done
config=$d/changeable/config.cbang
sed -e 's/SMOOTHSCROLL_MS = .*/SMOOTHSCROLL_MS = 171.0d;/' \
    -e 's/SMOOTHSCROLL_REGIONS = .*/SMOOTHSCROLL_REGIONS = 2;/' \
    -e 's/BORDER_POINTS = .*/BORDER_POINTS = 3;/' \
    -e 's/TABSPACES = .*/TABSPACES = 16;/' \
    -e 's/CURSOR_SHAPE = .*/CURSOR_SHAPE = 6;/' \
    -e 's/case defaultbg: return .*/case defaultbg: return 0x010203;/' \
    -e 's/case 1: return .*/case 1: return 0xabcdef;/' "$config" > "$d/config"
mv "$d/config" "$config"
"$cbang" apply "$d" --quick
run --spare > "$d/warm"
wait "$p"
wait "$q"
cat "$d/out" "$d/warm"
grep -qx 'warm 3 16 6 66051 171' "$d/warm"
grep -qx 'settings 171 2 6 66051 3' "$d/out"
grep -qx 'kept true 1 1193046 107' "$d/out"
