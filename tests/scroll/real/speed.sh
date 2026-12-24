#!/bin/sh
# speed.sh FILE...: instructions the C st and the C! one take to parse each file
# in a 200 x 50 terminal with nothing drawn, per byte. ST_OLD=DIR adds the
# terminal in another checkout, to compare with.
set -eu
here=$(cd "$(dirname "$0")" && pwd); st=$(cd "$here/../../.." && pwd)
work=${ST_SPEED_WORK:-$HOME/.cache/st-scroll/speed/work}; cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
mkdir -p "$work"; rm -f "$work/failed"
cc -w -O3 -march=native -flto -D_XOPEN_SOURCE=600 -D_DEFAULT_SOURCE -DVERSION='"x"' -I"$st/c" -o "$work/ref" "$here/ref.c" "$here/stubs.c" \
    "$st"/c/st.c "$st"/c/vimnav.c "$st"/c/search.c "$st"/c/graphics.c "$st"/c/render/smoothscroll.c "$st"/c/render/smoothscroll_term.c -lm -lz &
for t in "$st" ${ST_OLD:-}; do
    p=$work/$(basename "$t")
    { sh "$t/tests/prog.sh" "$p" "$here/main.cbang"
      for f in $(find "$p/changeable/draw" -name '*.cbang'); do
          sed -E 's/^(void|bool) (xstartdraw|xdrawline|xdrawcursor|xfinishdraw)\(/\1 drawn_\2(/' "$f" >"$p.f" && cp "$p.f" "$f"; done
      "$cbang" build "$p" >"$p.log" 2>&1 || { cat "$p.log"; touch "$work/failed"; }; } &
done
wait; [ ! -e "$work/failed" ]
count() { perf stat -x, -e instructions:u,cycles:u "$@" 2>&1 >/dev/null | awk -F, '/instructions/ {i = $1} /cycles/ {c = $1} END {print i, c}'; }
run() {     # name, script: into the file `name`
    printf "$2" >"$work/script"
    RAW=$f count "$work/ref" <"$work/script" >"$work/ref.$1"
    for t in "$st" ${ST_OLD:-}; do
        p=$work/$(basename "$t"); cp "$work/script" "$p/data/"; cp "$f" "$p/data/raw"
        CBANG_BUDGET=20000000000 count "$cbang" --headless "$p" >"$p.$1"
    done
}
for file in "$@"; do     # the first 8 MB: main.cbang holds no more
    f=$work/bytes; head -c 8000000 "$file" >"$f"; size=$(wc -c <"$f")
    run none 'Z 50 200 1\n'; run all 'Z 50 200 1\nT 1000000\nG 65536\n'
    for t in ref "$st" ${ST_OLD:-}; do
        p=$work/$(basename "$t"); echo "$(cat "$p.none") $(cat "$p.all")" | awk -v s="$size" -v n="$(basename "$file") $(basename "$t")" '{printf "%-28s %7.1f instructions a byte, %6.1f cycles\n", n, ($3 - $1) / s, ($4 - $2) / s}'
    done
done
