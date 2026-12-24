#!/bin/sh
# All tests that need no window, three parts at a time: the same input to this
# st and to the C one. What a failed part said is shown.
#   tests/run.sh [PART...]      (whole/run.sh, with windows, is apart: 5 minutes)
set -u
here=$(cd "$(dirname "$0")" && pwd); out=$(mktemp -d "${TMPDIR:-/tmp}/st-tests.XXXXXX"); bad=0
[ $# -gt 0 ] || set -- core nav text draw gfx scroll app
one() { sh "$here/$1/run.sh" > "$out/$1" 2>&1; echo $? > "$out/$1.rc"; }
while [ $# -gt 0 ]; do
    now=$1; shift
    for p in 1 2; do [ $# -eq 0 ] || { now="$now $1"; shift; }; done
    for p in $now; do one "$p" & done
    wait
    for p in $now; do
        if [ "$(cat "$out/$p.rc")" = 0 ]; then echo "ok      $p"; else bad=1; echo "FAILED  $p"; tail -30 "$out/$p"; fi
    done
done
exit $bad
