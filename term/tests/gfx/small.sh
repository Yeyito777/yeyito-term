#!/bin/sh
# Make a test program of gfx/, lib/ and the shared files alone:
#   sh tests/gfx/small.sh OUT_DIR MAIN.cbang [VIDEODEVICE.cbang]
set -eu
here=$(cd "$(dirname "$0")" && pwd)
src=$here/../../changeable
rm -rf "$1/changeable"; mkdir -p "$1/changeable" "$1/data"
cp -R "$src/schema.cbang" "$src/config.cbang" "$src/util.cbang" "$src/lib" "$src/gfx" "$here/around.cbang" "$1/changeable/"
cp "$2" "$1/changeable/main.cbang"
[ -z "${3:-}" ] || cp "$3" "$1/changeable/gfx/videodevice.cbang"
