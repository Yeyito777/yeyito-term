#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cp -R "$here/../../play" "$dir/"
make -B -C "$dir/play" st-play
python3 "$here/play_pipe.py" "$dir/play/st-play"
