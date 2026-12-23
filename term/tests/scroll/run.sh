#!/bin/sh
# Smooth scrolling, the C and the C! given the same scripts: cases.txt, and
# three random ones; then real/run.sh, the same with the whole core. Usage: run.sh [SEED [STEPS]]
set -eu
here=$(cd "$(dirname "$0")" && pwd)
st=$(cd "$here/../../.." && pwd)
work=${TMPDIR:-/tmp}/st-scroll-test-$$
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/prog/changeable" "$work/prog/data"
for f in schema.cbang config.cbang util.cbang scroll/engine.cbang scroll/smoothscroll.cbang scroll/framelog.cbang; do
    cp "$st/term/changeable/$f" "$work/prog/changeable/"
done
cp "$here/main.cbang" "$here/fake.cbang" "$work/prog/changeable/"
cc -O1 -w -I"$st" -o "$work/ref" "$here/ref.c" -lm
compare() {
    cp "$1" "$prog/data/script"
    "$work/ref" <"$1" >"$work/want$n"
    "$cbang" --headless "$prog" >"$work/log$n" 2>&1 || { cat "$work/log$n"; exit 1; }
    cat "$prog"/data/out* >"$work/got$n"
    if ! cmp -s "$work/want$n" "$work/got$n"; then
        echo "smooth scrolling: differs from the C ($2)"; cat "$work/log$n" | tail -3
        diff "$work/want$n" "$work/got$n" | head -${LINES_SHOWN:-12}
        cp "$1" "${TMPDIR:-/tmp}/st-scroll-failed-$n"
        exit 1
    fi
    echo "smooth scrolling: $2: $(grep -c '^state' "$work/want$n") frames, $(grep -c '^draw' "$work/want$n") lines drawn, as the C"
}
seed=${1:-1}; steps=${2:-30000}
# four at a time, each in a copy of the program of its own
one() {
    n=$1; cp -R "$work/prog" "$work/prog$n"; prog=$work/prog$n
    if [ "$n" = 0 ]; then       # these with the frame log on
        : >"$prog/data/smoothscroll.log"
        export ST_SMOOTHSCROLL_LOG="$work/log.c"
        compare "$here/cases.txt" "hand-made cases"
        cut -d' ' -f2- "$work/log.c" | sed 's/-0\.0000/0.0000/g' >"$work/log.want"
        cut -d' ' -f2- "$prog/data/smoothscroll.log" | cmp - "$work/log.want" || { echo "smooth scrolling: the frame log differs"; exit 1; }
        return
    fi
    s=$((seed + n - 1))
    python3 "$here/generate.py" "$s" "$steps" >"$work/random$n"
    compare "$work/random$n" "random, seed $s"
}
"$cbang" build "$work/prog" >/dev/null
pids=
for n in 0 1 2 3; do one $n & pids="$pids $!"; done
bad=0
for p in $pids; do wait "$p" || bad=1; done
sh "$here/real/run.sh" "$seed" || bad=1
exit $bad
