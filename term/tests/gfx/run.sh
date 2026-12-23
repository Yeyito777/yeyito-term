#!/bin/sh
# The tests of gfx/ and lib/: the same input to the C and to the C!, compared.
#   sh tests/gfx/run.sh [SEED]
# Each test program is built once and then runs on several files at the same
# time, each in a directory of its own.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
seed=${1:-1}
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
top=${GFX_TEST_DIR:-${TMPDIR:-/tmp}/st-gfx-test-$(id -u)}
mkdir -p "$top"

# Three at once, the machine is shared; what a failed one said is shown.
bad=0 jobs='' njobs=0
finish() {
    for j in $jobs; do
        if wait "${j%%:*}"; then cat "$top/${j#*:}.log"; else bad=1; echo "FAILED: ${j#*:}"; tail -20 "$top/${j#*:}.log"; fi
    done
    jobs='' njobs=0
}
start() {
    name=$1; shift
    "$@" > "$top/$name.log" 2>&1 & jobs="$jobs $!:$name"
    njobs=$((njobs + 1)); [ $njobs -lt 3 ] || finish
}

build() { sh "$here/small.sh" "$top/$1.prog" "$here/$1_test.cbang" && nice "$cbang" build "$top/$1.prog"; }

# compare NAME PROGRAM REF: run both on NAME/cases
compare() {
    dir=$top/$1
    "$top/$3" "$dir/cases" > "$dir/c"
    rm -rf "$dir/prog"; cp -r "$top/$2.prog" "$dir/prog"; mkdir -p "$dir/prog/data"; cp "$dir/cases" "$dir/prog/data/"
    nice timeout 60 "$cbang" --headless --fps 0 "$dir/prog" 2>&1 | grep -v '^cbang: \(running\|stopped\)' > "$dir/cb" || true
    cmp "$dir/c" "$dir/cb" || { diff "$dir/c" "$dir/cb" | head -12; return 1; }
    echo "$1: $(wc -l < "$dir/c") lines the same"
}
# PNG and zlib: the same files read, to the same pixels, and the same refused
png() { mkdir -p "$top/png$1"; python3 "$here/png_cases.py" "$top/png$1/cases" 1500 "$1"; CBANG_BUDGET=2000000000 CBANG_PROFILE_CLOCK=1 compare "png$1" png png_ref; }
# commands and line movements: gfx NAME COUNT SEED [STYLE]
gfx() { mkdir -p "$top/$1"; python3 "$here/gfx_cases.py" "$top/$1/cases" "$2" "$3" ${4:-}
    # the test looks at every picture in one tick, which large ones are too much for
    [ "${4:-}" != big ] || export CBANG_BUDGET=100000000
    CBANG_PROFILE_CLOCK=1 compare "$1" gfx gfx_ref; }
# images covered by text: random frames
occ() { mkdir -p "$top/$1"; python3 "$here/occ_cases.py" "$top/$1/cases" 6000 "$2"; compare "$1" occ occ_ref; }

root=$here/../../..
cc -O2 -w -o "$top/png_ref" "$here/png_ref.c" -lz -lm
cc -O2 -w -I"$root" -o "$top/gfx_ref" "$here/gfx_ref.c" "$root/video.c" -lz -lm
cc -O2 -w -I"$root" -o "$top/occ_ref" "$here/occ_ref.c"
start build_png build png
start build_occ build occ
start build_gfx build gfx
finish
[ $bad = 0 ] || exit 1
start png1 png "$seed"
start png2 png $((seed + 1000))
start gfx1 gfx gfx1 1500 "$seed"
start gfx2 gfx gfx2 1500 $((seed + 1000))
start many gfx many 7000 $((seed * 2 + 1)) many
start occ1 occ occ1 "$seed"
start occ2 occ occ2 $((seed + 1000))
start big gfx big 60 $((seed * 2 + 1)) big
finish
exit $bad
