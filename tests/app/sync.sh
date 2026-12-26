#!/bin/sh
# A blocked refresh must not defer every completed update until the glide ends.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
sh "$here/../prog.sh" "$d" "$here/sync.cbang"
app="$d/changeable/app/app.cbang"
sed 's/window_visible()/t_seen/g; s/try graphics_hidden();//
     s/tick_early()/t_early/g; s/try draw();/try t_frame();/g
     s/try font_tick();//; s/try input_tick()/false/' "$app" > "$d/app"
mv "$d/app" "$app"
"$cbang" build "$d"
HOME="$d" "$cbang" --headless --fps 0 --ticks 2 "$d" > "$d/log" 2>&1
grep -q '^sync passed' "$d/log" || { cat "$d/log"; exit 1; }
echo "synchronized updates during a glide passed"
