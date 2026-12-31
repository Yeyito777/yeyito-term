#!/bin/sh
# The tests of app/: the same input to the C and to the C!, compared.
#   sh tests/app/run.sh [SEED | idle]
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../c" && pwd)
seed=${1:-1}
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
top=${APP_TEST_DIR:-$HOME/.cache/st-app-test}      # not /tmp: that is memory, and small
mkdir -p "$top/c" "$top/tmp"
export TMPDIR=$top/tmp
export CBANG_BUDGET=2000000000

idle() {
    sh "$here/../prog.sh" "$top/idle" "$here/idle.cbang"
    "$cbang" --headless --fps 0 "$top/idle" > "$top/idle.out" 2>&1 || { cat "$top/idle.out"; exit 1; }
    grep -q '^idle passed' "$top/idle.out" || { cat "$top/idle.out"; exit 1; }
    echo "hidden window sleeps when a font arrives"
}
if [ "$seed" = idle ]; then idle; exit; fi

# app/ and the memory it shares, without the other parts
part() {        # OUT MAIN MOCKS... : a program of app/ with this main and these mocks
    out=$1; main=$2; shift 2
    rm -rf "$out"; mkdir -p "$out/changeable/app" "$out/data"
    for f in schema config util keysyms; do cp "$here/../../changeable/$f.cbang" "$out/changeable/"; done
    cp "$here/../../changeable/app/"*.cbang "$out/changeable/app/"
    rm "$out/changeable/app/warm.cbang" "$out/changeable/app/control.cbang" "$out/changeable/app/aerospace.cbang"
    cp "$main" "$out/changeable/main.cbang"
    cp "$here/mocks.cbang" "$out/changeable/"
}
run() {         # compiled first: on a busy machine that takes longer than the test
    nice timeout 300 "$cbang" build "$1" > /dev/null
    nice timeout 50 "$cbang" --headless --fps 0 "$@" 2>&1 | grep -v '^cbang: \(running\|stopped\)' || true
}

CBANG="$cbang" sh "$here/sync.sh"

# The C st's objects, but for x.c, which the test includes
cd "$root"
for f in st graphics video clipboard5522 vimnav sshind notif persist cmdline search render/video_linux render/image_occlusion render/smoothscroll render/smoothscroll_term; do
    o=$top/c/$(basename "$f").o
    [ "$o" -nt "$f.c" ] && [ "$o" -nt config.h ] && [ "$o" -nt "$here/run.sh" ] && continue
    # The archived st.c keeps the -1 for base64 padding in plain char, unsigned on ARM.
    flags=
    [ "$f" != st ] || flags=-fsigned-char
    # shellcheck disable=SC2046,SC2086
    cc -w -O1 -fno-inline $flags -I. $(pkg-config --cflags fontconfig freetype2 xft) -DVERSION=\"test\" -D_XOPEN_SOURCE=600 -c "$f.c" -o "$o" &
done
wait
objcopy --globalize-symbol=base64dec "$top/c/st.o"
pkgs="fontconfig freetype2 xft $(sed -n 's/^VIDEOPKGS *= *//p' config.mk)"
libs="-lm -lrt -lz -lX11 -lXrandr -lutil -lXft -lGL -lpthread $(pkg-config --libs $pkgs)"
wraps=$(sed -n 's/.*__wrap_\([a-z0-9_]*\)(.*{.*/-Wl,--wrap=\1/p;s/^void __wrap_\([a-z]*\)(.*/-Wl,--wrap=\1/p' "$here/input_ref.c" | sort -u)
if [ ! "$top/input_ref" -nt "$here/input_ref.c" ] || [ ! "$top/input_ref" -nt x.c ] || [ ! "$top/input_ref" -nt "$here/run.sh" ]; then
    # shellcheck disable=SC2046,SC2086
    cc -w -O1 -I. $(pkg-config --cflags fontconfig freetype2 xft) -DVERSION=\"test\" -D_XOPEN_SOURCE=600 "$here/input_ref.c" "$top"/c/*.o $wraps $libs -o "$top/input_ref"
fi

# The same for macOS: its functions, cut out of backend.m, that need nothing of macOS
{
    echo 'typedef unsigned char BOOL;'
    for f in match kmap kittyModifier decodeUTF8 kittyKeycode kittyWrite handleKeyEvent buttonMask appGetsMouse mouseAction selectionType; do
        awk -v f="$f(" 'index($0, f) == 1 { print last; on = 1 } on { print } on && /^}/ { exit } { last = $0 }' macos/backend.m
    done
    echo 'static void (*mouseReportWrite)(const char *, size_t, int) = ttywrite;'
    for f in mouseReport reportedModifiers modifierChange; do
        awk -v f="$f(" 'index($0, f) == 1 { print last; on = 1 } on { print } on && /^}/ { exit } { last = $0 }' macos/backend.m
    done
} > "$top/mac_parts.h"
cc -w -O1 -I. -I"$top" "$here/mac_ref.c" -o "$top/mac_ref"

# Each test by itself, all at the same time.
input() {
    part "$top/input$1" "$here/input_test.cbang"
    d=$top/input$1
    cp "$here/input_mocks.cbang" "$d/changeable/app/clip.cbang"
    rm "$d/changeable/app/persist.cbang" "$d/changeable/app/app.cbang"
    python3 "$here/input_cases.py" "$d/data/cases" 30000 "$1"
    "$top/input_ref" "$d/data/cases" > "$d/c.txt"
    run "$d"
    cmp "$d/c.txt" "$d/data/out"
    echo "keys and mouse, seed $1: 30000 events the same"
}
mac() {
    part "$top/mac$1" "$here/input_test.cbang"
    d=$top/mac$1
    cp "$here/input_mocks.cbang" "$d/changeable/app/clip.cbang"
    rm "$d/changeable/app/persist.cbang" "$d/changeable/app/app.cbang"
    python3 "$here/input_cases.py" "$d/data/cases" 30000 "$1" mac
    "$top/mac_ref" "$d/data/cases" > "$d/c.txt"
    run "$d"
    cmp "$d/c.txt" "$d/data/out"
    echo "keys and mouse of macOS, seed $1: 30000 events the same"
}
clip() {
    d=$top/clip$1
    part "$d" "$here/clip_test.cbang"
    rm "$d/changeable/app/persist.cbang" "$d/changeable/app/app.cbang"
    printf 'bool app_mac;\nvoid persist_set_save_cmd(const byte[] s, int at, int n) { }\n' > "$d/changeable/app/persist.cbang"
    python3 "$here/clip_cases.py" "$d/data/cases" 8000 "$1"
    "$top/input_ref" clip "$d/data/cases" > "$d/c.txt"
    run "$d"
    cmp "$d/c.txt" "$d/data/out"
    echo "clipboard messages, seed $1: 8000 cases the same"
}
# A save of the C st, brought back by the C!
csave() {
    d=$top/csave$1; rm -rf "$d"
    mkdir -p "$d/home" "$d/prog"; cp -R "$top/persist/." "$d/prog/"
    dir=$(HOME=$d/home "$top/persist_ref" "$1" "$d/c.txt")
    run "$d/prog" --allow files -- c "$dir"
    cmp "$d/c.txt" "$d/prog/data/out"
    echo "a save of the C st, seed $1: $(($(wc -l < "$d/c.txt") - 1)) lines the same"
}
own() {
    d=$top/own$1; rm -rf "$d"; mkdir -p "$d"; cp -R "$top/persist/." "$d/"
    run "$d" -- own "$1" > "$d/said"
    cat "$d/said"; grep -q 'own save the same' "$d/said"
}

cc -w -O1 -I. -DVERSION=\"test\" "$here/persist_ref.c" -o "$top/persist_ref"
jobs=''
start() { name=$1${2:-}; "$@" > "$top/$name.log" 2>&1 & jobs="$jobs $!:$name"; }
bad=0
finish() {
    for j in $jobs; do
        if wait "${j%%:*}"; then cat "$top/${j#*:}.log"; else bad=1; echo "FAILED: ${j#*:}"; tail -20 "$top/${j#*:}.log"; fi
    done
    jobs=''
}
# Compiled once, and again only when the terminal's source has changed.
persist() {
    [ "$top/persist/built" -nt "$here/persist_test.cbang" ] && [ "$top/persist/built" -nt "$cbang" ] && [ -z "$(find "$here/../../changeable" -name '*.cbang' -newer "$top/persist/built")" ] && return
    rm -rf "$top/persist"
    sh "$here/../prog.sh" "$top/persist" "$here/persist_test.cbang"
    "$cbang" build "$top/persist"
    touch "$top/persist/built"
}
# The saves need the program that persist makes; the rest runs meanwhile.
saves() {
    persist
    start csave "$seed"; start csave $((seed * 4)); start own "$seed"; start own $((seed + 1)); start own full
    finish
    CBANG="$cbang" sh "$here/recovery.sh" || bad=1
    CBANG="$cbang" sh "$here/yank.sh" || bad=1
    return $bad
}
start saves; start idle; start input "$seed"; start input $((seed + 1000)); start clip "$seed"; start mac "$seed"
finish
exit $bad
