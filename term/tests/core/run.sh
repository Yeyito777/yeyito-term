#!/bin/sh
# The C! terminal against the C one: the same scripts to both, the same state
# after every step. No window.
#
#   sh term/tests/core/run.sh             a minute of random scripts
#   sh term/tests/core/run.sh FROM TO [OPS]    those seeds, on both platforms
#   sh term/tests/core/run.sh show SEED PLATFORM [OPS]   the first difference of one
#   sh term/tests/core/run.sh file FILE COLS ROWS        a recording
#   sh term/tests/core/run.sh bench FILE COLS ROWS       how long each takes for it
set -eu
here=$(cd "$(dirname "$0")" && pwd); st=$(cd "$here/../../.." && pwd)
work=${ST_CORE_WORK:-$HOME/.cache/st-core/test}
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
mkdir -p "$work/p/changeable" "$work/p/data"
cd "$work"
if [ "$(uname)" != Linux ]; then echo "core tests: Linux only, for both platforms' behaviour"; exit 0; fi
# Built again only when something they are made of is newer.
old() { out=$1; shift; [ ! -e "$out" ] || [ -n "$(find "$@" -newer "$out")" ]; }
if old gen "$here/gen.c"; then cc -O2 -w -o gen.new "$here/gen.c"; mv gen.new gen; fi
for v in 1 2; do
	old ref$v "$here/ref.c" "$st"/*.c "$st"/*.h "$st"/macos/emoji.c "$st"/render || continue
	f=; [ $v = 2 ] && f=-DST_NATIVE_MACOS
	# Five slips of the C, put right here since the C! does not have them:
	# getsel() looks at the cell before a line when a wrapped row is all blanks,
	# draw() at the one before column 0, cursor moves are not printed, and lines
	# deleted while scrolled up can move the view above the oldest line, a crash.
	# And a character whose low byte is 0 is a charset from beyond the table.
	sed -e 's/(!(last->mode & ATTR_WRAP) ||/(last < TLINE(y) || !(last->mode \& ATTR_WRAP) ||/' \
	    -e 's/if (term.line\[term.ocy\]\[term.ocx\].mode & ATTR_WDUMMY)/if (term.ocx > 0 \&\& term.line[term.ocy][term.ocx].mode \& ATTR_WDUMMY)/' \
	    -e 's/if (term.line\[term.c.y\]\[cx\].mode & ATTR_WDUMMY)/if (cx > 0 \&\& term.line[term.c.y][cx].mode \& ATTR_WDUMMY)/' \
	    -e 's/MIN(term.scr + n, HISTSIZE-1)/MIN(term.scr + n, MIN(term.histn, HISTSIZE-1))/' \
	    -e 's/(p = strchr(cs, ascii)) == NULL/!ascii || (p = strchr(cs, ascii)) == NULL/' \
	    -e 's/^\t\t    tfastcsi(buf/\t\t    !IS_SET(MODE_PRINT) \&\& tfastcsi(buf/' "$st/st.c" >st.c
	[ "$(diff "$st/st.c" st.c | grep -c '^>')" = 6 ] || { echo "core tests: st.c is another here, look at its slips again"; exit 1; }
	cc -O2 -fwrapv -w -I. -I"$st" $f "$here/ref.c" "$st/macos/emoji.c" -o ref$v.new; mv ref$v.new ref$v
done
rm -rf p/changeable; mkdir p/changeable
cp -R "$st/term/changeable/core" p/changeable/
cp "$st"/term/changeable/schema.cbang "$st"/term/changeable/config.cbang "$st"/term/changeable/util.cbang p/changeable/
cp "$here/main.cbang" "$here/mocks.cbang" "$here/pty.cbang" p/changeable/
"$cbang" build p >build.log 2>&1 || { cat build.log; exit 1; }

# Each lane has a copy of the built program, so that several run at once.
lane() {        # number
	mkdir -p l$1; rm -rf l$1/p; cp -R p l$1/p; cd l$1
}
both() {        # script, platform
	../ref$2 "$1" ref.out "$here/widths$2.txt"
	cp "$1" p/data/script; rm -f p/data/step p/data/out
	"$cbang" p --headless --fps 0 >run.log 2>&1 || true
	grep -E "failed|lost|differs" run.log && return 1
	cmp -s ref.out p/data/out
}
first() {       # script, platform: print what differs after the first bad step
	n=$(cmp ref.out p/data/out 2>/dev/null | sed 's/.*byte \([0-9]*\),.*/\1/'); [ -n "$n" ] || n=$(( $(wc -c <p/data/out) + 1 ))
	k=$(( (n - 1) / 4 )); echo "step $k differs"
	../ref$2 "$1" - "$here/widths$2.txt" $k | tr -d ':' | sed 's/  */ /g' >a.txt
	echo $k >p/data/step
	"$cbang" p --headless --fps 0 2>&1 | grep -v '^cbang' | tr -d ':' | sed 's/  */ /g' >b.txt
	diff a.txt b.txt | cut -c1-1500 | head -${LINES_SHOWN:-40}
}
case "${1:-}" in
show) lane show$2; ../gen "$2" "${4:-3000}" "$3" >s; if both s "$3"; then echo same; else first s "$3"; fi; exit ;;
file) for v in 1 2; do (lane file$v; ../gen file "$2" "$3" "$4" $v >s; if both s $v; then echo "same ($2, platform $v)"; else first s $v; exit 1; fi); done; exit ;;
esac
if [ "${1:-}" = bench ]; then
	# As config.mk builds it.
	cc -O3 -march=native -flto -w -I"$st" "$here/ref.c" "$st/macos/emoji.c" -o refb
	lane bench; cp "$2" p/data/script; printf '%-3s %-3s 8  ' "$3" "$4" >p/data/bench
	for k in 1 2 3; do
		../refb bench "$2" "$3" "$4" 8 "$here/widths1.txt"
		CBANG_PROFILE_CLOCK=1 CBANG_BUDGET=100000000000 "$cbang" p --headless --fps 0 2>&1 | grep -v ^cbang
	done
	exit
fi
# A real program in a pty, everything it writes printed to a file as well.
lane pty; rm -f "printed $$"
"$cbang" p --headless --allow pty --fps 100 -- "$PWD/printed $$" 2>&1 | grep -v '^cbang' >pty.out || true
{ cmp "printed $$" "$here/pty_printed.txt" && diff pty.out "$here/pty_want.txt"; } || { echo "core: a program in a pty: differs"; exit 1; }
rm -f "printed $$"; cd ..
from=${1:-1}; to=${2:-24}; ops=${3:-3000}; lanes=${CBANG_JOBS:-4}
work1() {
	lane $1; rm -f bad; bad=0; i=$((from + $1))
	while [ "$i" -le "$to" ]; do
		for v in 1 2; do
			../gen $i $ops $v >s
			both s $v || { echo "seed $i platform $v: differs (run.sh show $i $v $ops)"; bad=$((bad + 1)); }
		done
		i=$((i + lanes))
	done
	echo $bad >bad
}
n=0; while [ $n -lt $lanes ]; do (work1 $n) & n=$((n + 1)); done; wait
bad=0; n=0; while [ $n -lt $lanes ]; do bad=$((bad + $(cat l$n/bad))); n=$((n + 1)); done
echo "core: $(( (to - from + 1) * 2 )) scripts of $ops steps, $bad differ"
[ $bad = 0 ]
