#!/bin/sh
# The tests of app/: the same input to the C and to the C!, compared.
#   sh tests/app/run.sh [SEED]
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
seed=${1:-1}
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
top=${APP_TEST_DIR:-${TMPDIR:-/tmp}/st-app-test-$(id -u)}
mkdir -p "$top/c"
export CBANG_BUDGET=2000000000

# app/ and the memory it shares, without the other parts
part() {        # OUT MAIN MOCKS... : a program of app/ with this main and these mocks
    out=$1; main=$2; shift 2
    rm -rf "$out"; mkdir -p "$out/changeable/app" "$out/data"
    for f in schema config util keysyms; do cp "$here/../../changeable/$f.cbang" "$out/changeable/"; done
    cp "$here/../../changeable/app/"*.cbang "$out/changeable/app/"
    cp "$main" "$out/changeable/main.cbang"
    cp "$here/mocks.cbang" "$out/changeable/"
}
run() { nice timeout 60 "$cbang" --headless --fps 0 "$1" 2>&1 | grep -v '^cbang: \(running\|stopped\)' || true; }

# The C st's objects, but for x.c, which the test includes
cd "$root"
for f in st graphics video clipboard5522 vimnav sshind notif persist cmdline search render/video_linux render/image_occlusion render/smoothscroll render/smoothscroll_term; do
    o=$top/c/$(basename "$f").o
    [ "$o" -nt "$f.c" ] && [ "$o" -nt config.h ] && continue
    # shellcheck disable=SC2046
    cc -w -O1 -I. $(pkg-config --cflags fontconfig freetype2 xft) -DVERSION=\"test\" -D_XOPEN_SOURCE=600 -c "$f.c" -o "$o" &
done
wait
pkgs="fontconfig freetype2 xft $(sed -n 's/^VIDEOPKGS *= *//p' config.mk)"
libs="-lm -lrt -lz -lX11 -lXrandr -lutil -lXft -lGL -lpthread $(pkg-config --libs $pkgs)"
wraps=$(sed -n 's/.*__wrap_\([a-z0-9_]*\)(.*{.*/-Wl,--wrap=\1/p;s/^void __wrap_\([a-z]*\)(.*/-Wl,--wrap=\1/p' "$here/input_ref.c" | sort -u)
if [ ! "$top/input_ref" -nt "$here/input_ref.c" ] || [ ! "$top/input_ref" -nt x.c ]; then
    # shellcheck disable=SC2046,SC2086
    cc -w -O1 -I. $(pkg-config --cflags fontconfig freetype2 xft) -DVERSION=\"test\" -D_XOPEN_SOURCE=600 "$here/input_ref.c" "$top"/c/*.o $wraps $libs -o "$top/input_ref"
fi

part "$top/input" "$here/input_test.cbang"
cp "$here/input_mocks.cbang" "$top/input/changeable/app/clip.cbang"
python3 "$here/input_cases.py" "$top/input/data/cases" 30000 "$seed"
"$top/input_ref" "$top/input/data/cases" > "$top/input.c.txt"
run "$top/input"
cmp "$top/input.c.txt" "$top/input/data/out"
echo "keys and mouse, seed $seed: 30000 events the same"
