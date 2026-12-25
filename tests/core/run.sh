#!/bin/sh
# The C! terminal against the C one: the same scripts to both, the same state
# after every step. No window.
#
#   sh tests/core/run.sh             a minute of random scripts
#   sh tests/core/run.sh grid        grid and scrollback regressions only
#   sh tests/core/run.sh FROM TO [OPS]    those seeds, on both platforms
#   sh tests/core/run.sh full FROM TO [OPS]         the same with a full history
#   sh tests/core/run.sh show SEED PLATFORM [OPS]   the first difference of one; `full` after OPS: of one of those
#   sh tests/core/run.sh file FILE COLS ROWS        a recording
#   sh tests/core/run.sh bench FILE COLS ROWS       how long each takes for it
set -eu
here=$(cd "$(dirname "$0")" && pwd); st=$(cd "$here/../.." && pwd)
work=${ST_CORE_WORK:-$HOME/.cache/st-core/test}
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
mkdir -p "$work/p/changeable" "$work/p/data"
cd "$work"
# On Linux both platforms are tested, with the widths each system answers. On
# macOS the real thing: its own wcwidth(), its libc, its compiler.
me=1; platforms="1 2"
if [ "$(uname)" = Darwin ]; then me=2; platforms=2; fi
widths() { if [ $me = 2 ]; then echo -; else echo "$here/widths$1.txt"; fi; }
# Built again only when something they are made of is newer.
old() { out=$1; shift; [ ! -e "$out" ] || [ -n "$(find "$@" -newer "$out")" ]; }
if old gen "$here/gen.c"; then cc -O2 -w -o gen.new "$here/gen.c"; mv gen.new gen; fi
python3 "$here/reference.py" st-ref.c
for v in $platforms; do
	old ref$v "$here/ref.c" "$here/reference.py" "$st"/c/*.c "$st"/c/*.h "$st"/c/macos/emoji.c "$st"/c/render || continue
	f=; [ $v = 2 ] && f=-DST_NATIVE_MACOS
	cc -O2 -fwrapv -w -I. -I"$st/c" $f "$here/ref.c" "$st/c/macos/emoji.c" -o ref$v.new; mv ref$v.new ref$v
done
rm -rf p/changeable; mkdir p/changeable
cp -R "$st/changeable/core" p/changeable/
cp "$st"/changeable/schema.cbang "$st"/changeable/config.cbang "$st"/changeable/util.cbang p/changeable/
cp "$here/main.cbang" "$here/mocks.cbang" "$here/pty.cbang" "$here/worst.cbang" "$here/grid.cbang" p/changeable/
"$cbang" build p >build.log 2>&1 || { cat build.log; exit 1; }

# Each lane has a copy of the built program, so that several run at once.
lane() {        # number
	mkdir -p l$1; rm -rf l$1/p; cp -R p l$1/p; cd l$1
}
both() {        # script, platform
	../ref$2 "$1" ref.out "$(widths $2)"
	cp "$1" p/data/script; rm -f p/data/step p/data/out
	CBANG_BUDGET=100000000 "$cbang" p --headless --fps 0 >run.log 2>&1 || true
	grep -E "failed|lost|differs" run.log && return 1
	cmp -s ref.out p/data/out
}
first() {       # script, platform: print what differs after the first bad step
	n=$(cmp -l ref.out p/data/out 2>/dev/null | awk 'NR == 1 { print $1 }'); [ -n "$n" ] || n=$(( $(wc -c <p/data/out) + 1 ))
	k=$(( (n - 1) / 4 )); echo "step $k differs"
	../ref$2 "$1" - "$(widths $2)" $k | tr -d ':' | sed 's/  */ /g' >a.txt
	echo $k >p/data/step
	CBANG_BUDGET=100000000 "$cbang" p --headless --fps 0 2>&1 | grep -v '^cbang' | tr -d ':' | sed 's/  */ /g' >b.txt
	diff a.txt b.txt | cut -c1-1500 | head -${LINES_SHOWN:-40}
}
case "${1:-}" in
show) lane show$2; ../gen "$2" "${4:-3000}" "$3" ${5:-} >s; if both s "$3"; then echo same; else first s "$3"; fi; exit ;;
file) for v in $platforms; do (lane file$v; ../gen file "$2" "$3" "$4" $v >s; if both s $v; then echo "same ($2, platform $v)"; else first s $v; exit 1; fi); done; exit ;;
esac
(lane grid
 "$cbang" p --headless --fps 0 -- grid tests only >grid.log 2>&1 || { cat grid.log; exit 1; }
 if grep -Eq "failed|returned Error" grid.log; then cat grid.log; exit 1; fi
 grep -q '^grid passed' grid.log || { cat grid.log; exit 1; })
if [ "${1:-}" = grid ]; then echo "grid passed"; exit; fi
full=''; if [ "${1:-}" = full ]; then full=full; shift; set -- "$1" "$2" "${3:-200}"; fi
if [ "${1:-}" = bench ]; then
	# As config.mk builds it.
	cc -O3 -march=native -flto -w -I. -I"$st/c" "$here/ref.c" "$st/c/macos/emoji.c" -o refb
	lane bench; cp "$2" p/data/script; printf '%-3s %-3s 8  ' "$3" "$4" >p/data/bench
	for k in 1 2 3; do
		../refb bench "$2" "$3" "$4" 8 "$here/widths1.txt"
		CBANG_PROFILE_CLOCK=1 CBANG_BUDGET=100000000000 "$cbang" p --headless --fps 0 2>&1 | grep -v ^cbang
	done
	exit
fi
# A real program in a pty, everything it writes printed to a file as well. By
# the real clock: the simulated one runs ahead of the programs.
lane pty; rm -f "printed $$"
CBANG_PROFILE_CLOCK=1 "$cbang" p --headless --allow pty --fps 100 -- "$PWD/printed $$" 2>&1 | grep -v '^cbang' >pty.out || true
{ cmp "printed $$" "$here/pty_printed.txt" && { cat "$here/pty_want.txt"; echo "platform $me"; } | diff pty.out -; } || { echo "core: a program in a pty: differs"; exit 1; }
rm -f "printed $$"
# The dearest resizes: a tick has 20 million steps, and half a resize loses lines.
most=$(CBANG_BUDGET=2000000000 "$cbang" p --headless --fps 0 -- worst resize 2>&1 | tee worst.out | awk '$1 == "most" { print $2 }')
[ "${most:-99999999}" -lt 8000000 ] || { cat worst.out; echo "core: a resize takes too much of a tick"; exit 1; }
cd ..
from=${1:-1}; to=${2:-24}; ops=${3:-3000}; lanes=${CBANG_JOBS:-4}
work1() {
	lane $1; rm -f bad; bad=0; i=$((from + $1))
	while [ "$i" -le "$to" ]; do
		for v in $platforms; do
			../gen $i $ops $v $full >s
			both s $v || { echo "seed $i platform $v: differs (run.sh show $i $v $ops $full)"; bad=$((bad + 1)); }
		done
		i=$((i + lanes))
	done
	echo $bad >bad
}
n=0; while [ $n -lt $lanes ]; do (work1 $n) & n=$((n + 1)); done; wait
bad=0; n=0; while [ $n -lt $lanes ]; do bad=$((bad + $(cat l$n/bad))); n=$((n + 1)); done
echo "core: $(( (to - from + 1) * $(echo $platforms | wc -w) )) scripts of $ops steps, $bad differ"
[ $bad = 0 ]
