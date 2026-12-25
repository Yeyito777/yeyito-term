#!/bin/sh
# The tests of draw/, without a window: frames that were compared pixel by
# pixel with the C st's are still the same, and colours are read as X reads them.
#   sh tests/draw/run.sh [set]        set: take today's frames for right
# ("composing" the C draws only on macOS: that one was checked by eye.)
# With a window, against the C itself: pair.sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
top=${DRAW_TEST_DIR:-${TMPDIR:-/tmp}/st-draw-test-$(id -u)}
mkdir -p "$top" "$here/want"
# shellcheck disable=SC2046
[ "$top/fontdump" -nt "$here/fontdump.c" ] || cc -O1 -w "$here/fontdump.c" $(pkg-config --cflags --libs freetype2 fontconfig) -o "$top/fontdump"

# NAME WIDTH HEIGHT FOCUSED CURSOR PX "SELECTION AND ZOOM" [MORE]
frame() {
    d=$top/$1; rm -rf "$d"; cp -R "$top/built" "$d"; cp "$here/colours.txt" "$d/data/"
    python3 "$here/scene.py" $((($2 - 4) / 8)) $((($3 - 4) / 20)) "$d/data" "$5"
    [ -z "${8:-}" ] || printf "$8" >> "$d/data/scene.ansi"
    [ "$1" != pictures ] || python3 "$here/pics.py" 14 33 > "$d/data/scene.ansi"
    "$top/fontdump" "JetBrains Mono" "$6" "$d/data/runes.txt" "$d/data/font.bin" 14
    python3 -c "import struct, sys; v = list(map(int, sys.argv[2:])); open(sys.argv[1] + '/size.bin', 'wb').write(struct.pack('<3i', *v[:3])); open(sys.argv[1] + '/do.bin', 'wb').write(struct.pack('<8i', *(v[3:] + [0])[:8]))" "$d/data" "$2" "$3" "$4" $7
    timeout 100 "$cbang" --headless --allow files,pty --fps 20 "$d" > "$d/log" 2>&1 & p=$!
    i=0; until "$cbang" gpu "$d" 2>/dev/null | grep -qE ' ([4-9]|[1-9][0-9]+) frames'; do sleep 0.1; i=$((i + 1)); [ $i -lt 300 ] || { cat "$d/log"; return 1; }; done
    "$cbang" shot "$d" "$d/frame.ppm" > /dev/null
    "$cbang" errors "$d" | grep -v '^no unc' && { "$cbang" quit "$d" > /dev/null; return 1; }
    "$cbang" quit "$d" > /dev/null; wait $p || true
    python3 "$here/marks.py" "$d/frame.ppm" "$here/want/$1.z" $set
}
# Compiled once, and again only when a source has changed.
built() {
    b=$top/built
    [ -f "$b/done" ] && [ -z "$(find "$here/../../changeable" "$here" -newer "$b/done" -type f ! -name '*.z' ! -name '*.py' ! -name '*.sh')" ] && return
    rm -rf "$b"; sh "$here/../prog.sh" "$b" "$here/ansi_main.cbang"
    rm -rf "$b/changeable/text"; cp "$here/font_dumped.cbang" "$b/changeable/"
    "$cbang" build "$b" > /dev/null; touch "$b/done"
}
# The terminal itself: its first video comes into a frame that has an image already.
first_video() {
    d=$top/term; rm -rf "$d/changeable"; mkdir -p "$d"; cp -R "$here/../../changeable" "$d/"
    "$cbang" build "$d" > /dev/null
    "$cbang" "$d" --headless --size 900x600 --allow pty,clipboard,files -- -e python3 "$here/first_video.py" "$top/first.h264" > "$d/log" 2>&1 & p=$!
    i=0; until "$cbang" dump "$d" gfx_video_count 2>/dev/null | grep -q '= 1'; do sleep 0.1; i=$((i + 1)); [ $i -lt 600 ] || { cat "$d/log"; kill $p; return 1; }; done
    sleep 1.5; wrong=$("$cbang" errors "$d" | grep -v '^no unc') || true
    drawn=$("$cbang" gpu "$d" | sed -n 's/.* \([0-9]*\) frames drawn.*/\1/p')
    "$cbang" quit "$d" > /dev/null; wait $p || true
    [ -z "$wrong" ] && [ "${drawn:-0}" -gt 10 ] || { echo "$wrong ($drawn frames)"; return 1; }
    echo "first video beside an image: every frame drawn"
}
set=${1:-}; jobs=''
start() { n=$1$2; "$@" > "$top/$n.log" 2>&1 & jobs="$jobs $!:$n"; }
bad=0
finish() {
    for j in $jobs; do wait "${j%%:*}" || { bad=1; echo "FAILED: ${j#*:}"; }; tail -n 20 "$top/${j#*:}.log"; done
    jobs=''
}
start built ''
finish
start frame block 640 480 1 2 14 "0 0 0 0 0 0 0"
start frame selected 640 480 1 4 14 "1 2 9 40 18 1 0" '\033[?5h'
start frame unfocused 641 361 0 2 14 "0 0 0 0 0 0 0"
start frame tall 901 359 1 6 15 "0 0 0 0 0 0 0"
finish
start frame pictures 700 431 1 2 14 "0 0 0 0 0 0 0"
start frame composing 640 480 1 2 14 "0 0 0 0 0 0 0 1" '\033[3;40H'
start first_video ''
finish
diff "$here/colours_want.txt" "$top/block/data/out.txt" && echo "colours: $(wc -l < "$here/colours.txt") read as X reads them" || bad=1
exit $bad
