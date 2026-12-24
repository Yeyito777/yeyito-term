#!/bin/sh
# The whole core with smooth scrolling, the C st and the C! one given the same
# bytes: nvim and Exocortex's TUI as recorded, and scenes of play.py. What
# draw() draws in every frame is compared, at 60, 120 and 165 Hz. run.sh [SEED]
set -eu
here=$(cd "$(dirname "$0")" && pwd)
st=$(cd "$here/../../../.." && pwd)
work=${TMPDIR:-/tmp}/st-scroll-real-$$
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
seed=${1:-1}
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/o"
# the C crashes when lines are deleted while the view is scrolled up: put right, as in tests/core/run.sh
sed 's/MIN(term.scr + n, HISTSIZE-1)/MIN(term.scr + n, MIN(term.histn, HISTSIZE-1))/' "$st/st.c" >"$work/st.c"
for f in st vimnav search graphics render/smoothscroll render/smoothscroll_term; do
    cc -c -w -O1 -D_XOPEN_SOURCE=600 -D_DEFAULT_SOURCE -DVERSION='"x"' -I"$st" -o "$work/o/$(basename $f).o" "$([ $f = st ] && echo "$work" || echo "$st")/$f.c" &
done
wait
cc -w -O1 -D_XOPEN_SOURCE=600 -D_DEFAULT_SOURCE -I"$st" -o "$work/ref" "$here/ref.c" "$here/stubs.c" "$work"/o/*.o -lm -lz
sh "$st/term/tests/prog.sh" "$work/prog" "$here/main.cbang"
for f in $(find "$work/prog/changeable/draw" -name '*.cbang'); do
    sed -E 's/^(void|bool) (xstartdraw|xdrawline|xdrawcursor|xfinishdraw)\(/\1 drawn_\2(/' "$f" >"$work/f" && cp "$work/f" "$f"
done
"$cbang" build "$work/prog" >"$work/log" 2>&1 || { cat "$work/log"; exit 1; }
one() {     # name, then play.py's arguments
    n=$1; shift; what="$*"; prog=$work/prog$n
    cp -R "$work/prog" "$prog"
    (cd "$here" && python3 play.py "$@") >"$prog/data/script"
    "$work/ref" <"$prog/data/script" >"$work/want$n" 2>"$work/err$n" || { echo "the C failed ($what)"; exit 1; }
    CBANG_BUDGET=200000000 "$cbang" --headless "$prog" >"$work/log$n" 2>&1 || { cat "$work/log$n"; exit 1; }
    cat "$prog"/data/out* >"$work/got$n"
    if ! cmp -s "$work/want$n" "$work/got$n"; then
        echo "differs from the C ($what)"; tail -3 "$work/log$n"
        diff "$work/want$n" "$work/got$n" | cut -c1-300 | head -${LINES_SHOWN:-8}
        exit 1
    fi
    echo "$what: $(grep -c '^frame' "$work/want$n") frames, $(grep -c '^line' "$work/want$n") lines drawn, $(grep -c 'shift -*[1-9]' "$work/want$n") shifted, as the C"
}
bad=0
batch() { for p in $pids; do wait "$p" || bad=1; done; pids=; }
pids=
[ "${2:-}" = flood ] || {
one 0 scenes 6060 1 & pids="$pids $!"
one 1 scenes 16667 2 & pids="$pids $!"
one 2 nvim.rec 8333 2 & pids="$pids $!"
one 3 nvim.rec 16667 1 & pids="$pids $!"
batch
one 4 exocortex.rec 6060 1 & pids="$pids $!"
one 5 exocortex.rec 16667 1 & pids="$pids $!"
one 6 exocortex.rec 8333 1 "$seed" & pids="$pids $!"
one 7 nvim.rec 6060 2 "$seed" & pids="$pids $!"
batch
}
one 8 flood 6060 1 "$seed" & pids="$pids $!"
one 9 flood 16667 2 $((seed + 1000)) & pids="$pids $!"
one 10 flood 8333 1 $((seed + 2000)) & pids="$pids $!"
one 11 flood 6060 2 $((seed + 3000)) & pids="$pids $!"
batch
exit $bad
