#!/bin/sh
# The tests of nav/, against the C: the regular expressions against glibc's; vim
# navigation, search and the command line against the real st.c, vimnav.c, search.c
# and cmdline.c, given the same random screens and keys; and what the command line,
# the ssh name and the notifications draw.
#   sh tests/nav/run.sh [SEED [STEPS]]
set -eu
here=$(cd "$(dirname "$0")" && pwd)
st=$(cd "$here/../.." && pwd)
seed=${1:-1}; steps=${2:-10000}
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
work=${TMPDIR:-/tmp}/st-nav-test-$$
export CBANG_BUDGET=2000000000
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/c" "$work/nav/changeable" "$work/nav/data"

# The C
o="-O1 -w -D_DEFAULT_SOURCE -D_XOPEN_SOURCE=600 -I$st/c"
m="-Dmalloc=ref_malloc -Drealloc=ref_realloc -Dfree=ref_free -Dstrdup=ref_strdup"
cd "$work/c"
python3 "$st/tests/core/reference.py" st.c
cc $o $m -Dwrite=ref_write -c st.c -o st.o &
# A wrapped search also visits the part of its starting row it skipped.
[ "$(grep -Fc 'for (i = 1; i < total; i++)' "$st/c/search.c")" = 2 ]
sed 's/for (i = 1; i < total; i++)/for (i = 1; i <= total; i++)/' "$st/c/search.c" > search.c
cc $o $m -Dregcomp=ref_regcomp -c search.c -o search.o &
cc $o $m -c "$here/nav_vim.c" & cc $o $m -c "$here/nav_cl.c" & cc $o -c "$here/nav_c.c" &
cc -O2 -w -I"$st/c" "$here/regex_c.c" -o regex_c &
cc -O1 -w -I"$st/c" -D_XOPEN_SOURCE=600 $(pkg-config --cflags xft fontconfig freetype2) "$here/overlay_c.c" -o overlay_c &
wait
# what else st.c calls does nothing
nm ./*.o | awk 'NF==3 && $2!="U"{print $3}' | sort -u > have
nm -u ./*.o | awk 'NF==2{print $2}' | sort -u | grep -E '^(graphics|smoothscroll|persist|x[a-z]|clip5522)' |
    comm -23 - have | sed 's/.*/long &() { return 0; }/' > stubs.c
cc -w -c stubs.c
cc ./*.o -lutil -o nav_c

# The C!: core/ and nav/ with fakes for the rest, and two files of nav/ alone
part() {        # NAME MAIN FILE...
    p=$work/$1; m=$2; shift 2
    mkdir -p "$p/changeable" "$p/data"
    for f in "$@"; do cp -R "$f" "$p/changeable/"; done
    cp "$here/$m" "$p/changeable/main.cbang"
    "$cbang" build "$p" >"$p/log" 2>&1 || { cat "$p/log"; exit 1; }
}
t=$st/changeable
mkdir "$work/some"; cp -R "$t/nav" "$work/some/"; rm "$work/some/nav/overlays.cbang"
part nav nav_main.cbang "$t/core" "$work/some/nav" "$t"/*.cbang "$here/fake.cbang" "$here/fake_overlays.cbang"
part regex regex_main.cbang "$t/nav/regex.cbang" "$t/nav/uniclass.cbang" "$t/nav/search.cbang" "$t/schema.cbang" "$t/util.cbang"
part draw overlay_main.cbang "$t/nav/cmdline.cbang" "$t/nav/overlays.cbang" "$t/schema.cbang" "$t/config.cbang" "$t/util.cbang" "$t/keysyms.cbang"

play() {        # PROGRAM: without cbang's own lines
    nice timeout 50 "$cbang" --headless --fps 0 "$1" 2>&1 | grep -v '^cbang: \(running\|stopped\)' || true
}
# Both hits are on the same row. /x finds the second, n must wrap to
# the first, and N back to the second.
d=$work/wrap; cp -R "$work/nav" "$d"
cat >"$d/data/script" <<EOF
n 20 3
w 7820780d0a
k ff1b 1 1b
k 6b 0 6b
k 30 0 30
k 2f 0 2f
k 78 0 78
k ff0d 0 0d
k 6e 0 6e
k 4e 1 4e
EOF
play "$d"
for state in '8 | nav 1 2,0' '9 | nav 1 0,0' '10 | nav 1 2,0'; do
    grep -q "^$state " "$d/data/states0" || { tail -3 "$d/data/states0"; exit 1; }
done
# On the middle line of A, B, C select B with v. At either scroll
# limit Ctrl+E or Ctrl+Y must leave y copying just B.
for key in 65 79; do
    d=$work/limit$key; cp -R "$work/nav" "$d"
    cat >"$d/data/script" <<EOF
n 8 3
w 410d0a420d0a43
k ff1b 1 1b
k 6b 0 6b
k 30 0 30
k 76 0 76
k $key 4
k 79 0 79
EOF
    play "$d"
    grep -q ' sel:42 copy:' "$d/data/states0" || { tail -1 "$d/data/states0"; exit 1; }
done
# Select B in history (gg j 0 v), let output append a line, then extend
# right and yank. The anchor should still be on B.
# With margins the first row in the region moves above the header BC.
for append in 0d0a46 1b5b323b33721b5b333b31480d0a46; do
d=$work/anchor$append; cp -R "$work/nav" "$d"
cat >"$d/data/script" <<EOF
n 8 3
w 410d0a42430d0a440d0a45
k ff1b 1 1b
k 67 0 67
k 67 0 67
k 6a 0 6a
k 30 0 30
k 76 0 76
w $append
k 6c 0 6c
k 79 0 79
EOF
play "$d"
grep -q ' sel:4243 copy:' "$d/data/states0" || { tail -1 "$d/data/states0"; exit 1; }
done
navigate() {
    d=$work/run$1; cp -R "$work/nav" "$d"           # with its build
    python3 "$here/nav_cases.py" "$1" "$steps" >"$d/data/script"
    (timeout 50 "$work/c/nav_c" <"$d/data/script" >"$d/want") 2>/dev/null || true
    play "$d"
    cat $(ls "$d"/data/states* | sort -V) >"$d/got"
    python3 "$here/nav_cmp.py" "$d/want" "$d/got" "$d/data/script" "seed $1"
    rm -rf "$d"
}
draws() {
    d=$work/draw$1; cp -R "$work/draw" "$d"
    python3 "$here/overlay_cases.py" "$1" "$steps" >"$d/data/script"
    "$work/c/overlay_c" <"$d/data/script" >"$d/want"
    play "$d"
    cat $(ls "$d"/data/drawn* | sort -V) >"$d/got"
    if ! cmp -s "$d/want" "$d/got"; then echo "overlays: differ from the C (seed $1)"; diff "$d/want" "$d/got" | head -12; return 1; fi
    echo "overlays: seed $1: $(grep -c ^end "$d/want") frames, $(grep -c '^rect\|^text' "$d/want") boxes and texts, as the C's"
}
regex() {
    d=$work/regex
    "$work/c/regex_c" gen "$1" 8000 >"$d/data/cases"
    timeout 50 "$work/c/regex_c" run <"$d/data/cases" >"$d/want"
    play "$d"
    python3 "$here/regex_cmp.py" "$d/data/cases" "$d/want" "$d/data/answers"
}
# a few at a time; the odd seeds are mostly about one thing: the command line, text
# objects, zsh's selection
bad=0; pids=; n=0
later() {
    "$@" & pids="$pids $!"; n=$((n + 1))
    if [ $n = "${CBANG_JOBS:-4}" ]; then gather; fi
}
gather() { for p in $pids; do wait "$p" || bad=1; done; pids=; n=0; }
for i in 0 1 2 3 4 5 6 7; do later navigate $((seed + i)); done
later regex "$seed"
later draws "$seed"; later draws $((seed + 1))
gather
exit $bad
