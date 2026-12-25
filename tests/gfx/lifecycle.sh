#!/bin/sh
# Headless regressions with a fake sound device and clock.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
sh "$here/small.sh" "$dir" "$here/lifecycle.cbang" "$here/video_device.cbang"
ffmpeg -v error -f lavfi -i color=size=64x48 -frames:v 1 -c:v libx264 -threads 1 -bf 0 "$dir/data/frame.h264"
timeout 30 "$cbang" --headless --fps 0 "$dir" > "$dir/log" 2>&1 || { cat "$dir/log"; exit 1; }
grep -x 'lifecycle ok' "$dir/log" || { cat "$dir/log"; exit 1; }
