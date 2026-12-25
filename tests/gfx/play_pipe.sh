#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cp -R "$here/../../play" "$dir/"
cp "$here/play_poll.c" "$dir/play/"
make -B -C "$dir/play" st-play OBJ="play_poll.o media.o flow.o out.o input.o"
python3 "$here/play_pipe.py" "$dir/play/st-play"
