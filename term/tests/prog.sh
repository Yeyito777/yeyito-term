#!/bin/sh
# Make a test program: the terminal's own source with another main.cbang.
#   sh tests/prog.sh OUT_DIR MAIN.cbang [FILE_FOR_DATA ...]
# It lands in OUT_DIR, ready for `cbang --headless OUT_DIR`; the files go to
# OUT_DIR/data, where file_read finds them.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
out=$1; main=$2; shift 2
mkdir -p "$out/changeable" "$out/data"
rm -rf "$out/changeable.new"
cp -R "$here/changeable" "$out/changeable.new"
cp "$main" "$out/changeable.new/main.cbang"
rm -rf "$out/changeable"; mv "$out/changeable.new" "$out/changeable"
for f in "$@"; do cp "$f" "$out/data/"; done
