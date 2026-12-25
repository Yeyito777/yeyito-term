#!/bin/sh
# The tests of gfx/ and lib/: the same input to the C and to the C!, compared.
#   sh tests/gfx/run.sh [SEED]
# Each test program is built once and then runs on several files at the same
# time, each in a directory of its own.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
seed=${1:-1}
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
top=${GFX_TEST_DIR:-$HOME/.cache/st-gfx-test}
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

build() { sh "$here/small.sh" "$top/$1.prog" "$here/$1_test.cbang" ${2:+"$here/$2"} && nice "$cbang" build "$top/$1.prog"; }

# compare NAME PROGRAM REF [JUDGE]: run both on NAME/cases
compare() {
    dir=$top/$1
    "$top/$3" "$dir/cases" > "$dir/c"
    rm -rf "$dir/prog"; cp -r "$top/$2.prog" "$dir/prog"; mkdir -p "$dir/prog/data"; cp "$dir/cases" "$dir/prog/data/"
    nice timeout 60 "$cbang" --headless --fps 0 "$dir/prog" 2>&1 | grep -v '^cbang: \(running\|stopped\)' > "$dir/cb" || true
    [ -z "${4:-}" ] || { python3 "$here/$4" "$dir/c" "$dir/cb"; return; }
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
# videos: commands and packets of real streams, with a clock and a sound device of its own
video() { mkdir -p "$top/$1"; python3 "$here/video_cases.py" "$top/$1/cases" "$2" "$3" "$top/clips" ${4:-}
    [ -z "${4:-}" ] || export CBANG_BUDGET=2000000000   # packets of many megabytes in one tick
    CBANG_PROFILE_CLOCK=1 compare "$1" video video_ref video_same.py; }
# three tones that begin one after the other: no gap and no jump in what is
# heard, and all of them in it (steps between samples, and peaks, of each half second)
# The three alone, where they are steepest together, step by 0.0216.
tones() { dir=$top/tones; mkdir -p "$dir"; python3 "$here/video_cases.py" "$dir/cases" 0 "$1" "$top/clips" sound
    rm -rf "$dir/prog"; cp -r "$top/video.prog" "$dir/prog"; mkdir -p "$dir/prog/data"; cp "$dir/cases" "$dir/prog/data/"
    CBANG_PROFILE_CLOCK=1 nice timeout 60 "$cbang" --headless --fps 0 "$dir/prog" > "$dir/cb" 2>&1
    awk '$2 == "step" { n++; if ($3 > 0.022) { print "a jump:", $0; bad = 1 } peak = $5 } END { print "tones: " n " half seconds, peak " peak; exit bad || n != 7 || peak < 0.2 }' "$dir/cb"; }
# a stream that happens now: each picture at once, and the newest after a stall
live() { dir=$top/live; mkdir -p "$dir"; python3 "$here/video_cases.py" "$dir/cases" 0 1 "$top/clips" live
    rm -rf "$dir/prog"; cp -r "$top/video.prog" "$dir/prog"; mkdir -p "$dir/prog/data"; cp "$dir/cases" "$dir/prog/data/"
    CBANG_PROFILE_CLOCK=1 nice timeout 60 "$cbang" --headless --fps 0 "$dir/prog" > "$dir/cb" 2>&1
    sed -n 's/.* \(state=[a-z]* pos=[-0-9]*\) .*shown=\([0-9]*\) dropped=\([0-9]*\) rx=[0-9]*\( live=1\)*.*/\1 \2 \3\4/p; s/^[0-9]* \(picture .*\)/\1/p' "$dir/cb" |
        awk '/^state/ { print $1, $2, "count=" $3 + $4, $5; next } { print }' | diff "$dir/cases.want" -
    echo "live: $(wc -l < "$dir/cases.want") answers right"; }

root=$here/../../c
cc -O2 -w -o "$top/png_ref" "$here/png_ref.c" -lz -lm
cc -O2 -w -I"$root" -o "$top/gfx_ref" "$here/gfx_ref.c" "$root/video.c" -lz -lm
cc -O2 -w -I"$root" -o "$top/occ_ref" "$here/occ_ref.c"
cc -O1 -w -I"$root" -I"$root/render" -o "$top/video_ref" "$here/video_ref.c" "$root/video.c" $(pkg-config --cflags --libs libavcodec libavutil libswscale libpulse) -lz -lm -lpthread
start build_png build png
start build_occ build occ
start build_gfx build gfx
start build_video build video video_device.cbang
start lifecycle sh "$here/lifecycle.sh"
start yank sh "$here/yank.sh"
if pkg-config --exists libavformat libswresample; then start play_pipe sh "$here/play_pipe.sh"; fi
finish
[ $bad = 0 ] || exit 1
start png1 png "$seed"
start png2 png $((seed + 1000))
start gfx1 gfx gfx1 1500 "$seed"
start gfx2 gfx gfx2 1500 $((seed + 1000))
start many gfx many 7000 $((seed * 2 + 1)) many
start occ1 occ occ1 "$seed"
start occ2 occ occ2 $((seed + 1000))
start tones tones "$seed"
start live live
start edges video edges 0 "$seed" edges
start video1 video video1 200 "$seed"
start video2 video video2 200 $((seed + 1000))
start big gfx big 60 $((seed * 2 + 1)) big
finish
exit $bad
