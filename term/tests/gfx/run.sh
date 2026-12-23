#!/bin/sh
# The tests of gfx/ and lib/: the same input to the C and to the C!, compared.
#   sh tests/gfx/run.sh [SEED]
# The parts do not depend on each other and run at the same time, each in a
# directory of its own; what a failed one printed is shown.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
seed=${1:-1}
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
top=${GFX_TEST_DIR:-${TMPDIR:-/tmp}/st-gfx-test-$(id -u)}
mkdir -p "$top"
export CBANG_BUDGET=2000000000 CBANG_PROFILE_CLOCK=1

run_cb() { nice timeout 60 "$cbang" --headless --fps 0 "$1" 2>&1 | grep -v '^cbang: \(running\|stopped\)' || true; }

# PNG and zlib: the same files read, to the same pixels, and the same refused
png() {
    dir=$top/png$1; mkdir -p "$dir"
    python3 "$here/png_cases.py" "$dir/cases" 1500 "$1"
    "$top/png_ref" "$dir/cases" > "$dir/c"
    sh "$here/../prog.sh" "$dir/prog" "$here/png_test.cbang" "$dir/cases"
    run_cb "$dir/prog" > "$dir/cb"
    cmp "$dir/c" "$dir/cb"
    echo "png, seed $1: $(wc -l < "$dir/c") cases the same"
}

cc -O2 -w -o "$top/png_ref" "$here/png_ref.c" -lz -lm
jobs=''
start() { name=$1$2; "$@" > "$top/$name.log" 2>&1 & jobs="$jobs $!:$name"; }
start png "$seed"
start png $((seed + 1000))
start png $((seed + 2000))
bad=0
for j in $jobs; do
    if wait "${j%%:*}"; then cat "$top/${j#*:}.log"; else bad=1; echo "FAILED: ${j#*:}"; tail -20 "$top/${j#*:}.log"; fi
done
exit $bad
