#!/bin/sh
# Apply edited defaults to a terminal with a private pty. No display needed.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
d=$(mktemp -d)
trap '"$cbang" quit "$d" >/dev/null 2>&1 || :; rm -rf "$d"' EXIT
sh "$here/../prog.sh" "$d" "$here/update.cbang"
"$cbang" build "$d"
"$cbang" --headless --allow pty,files "$d" -- -e /bin/cat >"$d/out" 2>"$d/log" & p=$!
n=0
until [ -s "$d/data/ready" ]; do
    n=$((n+1))
    [ "$n" -lt 200 ] || { cat "$d/log"; exit 1; }
    sleep 0.05
done
config=$d/changeable/config.cbang
sed -e 's/SMOOTHSCROLL_MS = .*/SMOOTHSCROLL_MS = 171.0d;/' \
    -e 's/SMOOTHSCROLL_REGIONS = .*/SMOOTHSCROLL_REGIONS = 2;/' \
    -e 's/CURSOR_SHAPE = .*/CURSOR_SHAPE = 6;/' \
    -e 's/case defaultbg: return .*/case defaultbg: return 0x010203;/' \
    -e 's/case 1: return .*/case 1: return 0xabcdef;/' "$config" > "$d/config"
mv "$d/config" "$config"
"$cbang" apply "$d" --quick
wait "$p"
cat "$d/out"
grep -qx 'settings 171 2 6 66051' "$d/out"
grep -qx 'kept true 1 1193046 107' "$d/out"
