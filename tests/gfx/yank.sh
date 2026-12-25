#!/bin/sh
# Exercise the real image store and selection paths with a private clipboard.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
sh "$here/../prog.sh" "$dir" "$here/yank.cbang"
cd "$dir/changeable"
sed 's/clip_write(/test_write(/g' app/clip.cbang > clip.tmp
mv clip.tmp app/clip.cbang
# Make even a tiny image take another tick, independent of host speed.
sed 's/bool gfx_time(long start) {/bool gfx_time(long start) { if (test_hold) { return false; }/' gfx/unpack.cbang > unpack.tmp
mv unpack.tmp gfx/unpack.cbang
timeout 100 "$cbang" --headless --fps 0 "$dir" > "$dir/log" 2>&1 || { cat "$dir/log"; exit 1; }
if grep -q "^pending image" "$dir/log"; then cat "$dir/log"; exit 1; fi
grep -x 'image yank passed' "$dir/log" || { cat "$dir/log"; exit 1; }
