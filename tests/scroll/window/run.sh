#!/bin/sh
# Beside the C st, in two nested desktops: still pictures at given offsets, with
# text and with images, then real motion. About a minute. ST=path of the C st.
# Pacing says something only on a quiet machine, and the nested screen itself
# shows about 60 pictures a second.  run.sh [still|move]: one half only.
# KEEP=DIR keeps what was recorded there.
here=$(cd "$(dirname "$0")" && pwd); term=$(cd "$here/../../.." && pwd); st=${ST:-$HOME/Config/st/c/st}; fps=${FPS:+--fps $FPS}; cbang=${CBANG:-cbang}
d=$(mktemp -d); n=$$; rc=0
finish() { touch "$d/go"; echo 99 >"$d/step"; for k in c cb; do dwm stop scroll$k$n; done >/dev/null 2>&1; [ -n "$KEEP" ] && mv "$d" "$KEEP" || rm -rf "$d"; }
trap finish EXIT; trap 'exit 1' INT TERM
cc -O2 -o "$d/grab" "$here/grab.c" -lX11 || exit 1
# built before there is a window to wait for
"$cbang" --headless --ticks 1 --allow pty,clipboard,files "$term" -- -e true >"$d/build.out" 2>&1 || { cat "$d/build.out"; exit 1; }
for k in c cb; do dwm start scroll$k$n >/dev/null || exit 1; done
C=$(dwm -e scrollc$n display | grep -o ':[0-9]*' | head -1); B=$(dwm -e scrollcb$n display | grep -o ':[0-9]*' | head -1)
[ -n "$C" ] && DISPLAY=$C xdotool getdisplaygeometry >/dev/null && DISPLAY=$B xdotool getdisplaygeometry >/dev/null || { echo "a nested desktop is not there: $C $B"; exit 1; }
begin() {        # begin SCRIPT ARG...: in both; $W is each one's name
	s=$1; shift; rm -f "$d"/step_ready_*
	dwm -e scrollc$n run -- env ST_SMOOTHSCROLL_LOG="$d/c.log" "$st" -e python3 -B "$here/$s" $(echo "$@" | sed 's/WHO/c/') >/dev/null 2>&1 &
	dwm -e scrollcb$n run -- env ST_SMOOTHSCROLL_LOG=1 "$cbang" --many $fps --allow pty,clipboard,files --class St "$term" -- -e python3 -B "$here/$s" $(echo "$@" | sed 's/WHO/cb/') >"$d/cb.out" 2>&1 &
	i=0; while [ $i -lt 300 ]; do
		c=$(DISPLAY=$C xdotool search --onlyvisible --class st 2>/dev/null | head -1); b=$(DISPLAY=$B xdotool search --onlyvisible --class '^(St|st-256color)$' 2>/dev/null | head -1)
		[ -n "$c" ] && [ -n "$b" ] && [ -e "$d/step_ready_c" ] && [ -e "$d/step_ready_cb" ] && break; i=$((i+1)); sleep .1
	done
	[ $i -lt 300 ] || { echo "no terminal came: C '$c', C! '$b'"; cat "$d/cb.out"; exit 1; }
	sleep 1
	geometry() { DISPLAY=$1 xdotool getwindowgeometry --shell "$2" | sed -n 's/^\(X\|Y\|WIDTH\|HEIGHT\)=//p' | tr '\n' ' '; }
	i=0; while :; do      # the same place and size, or a row lower where a window manager tiles only one of them; a busy machine takes a while
		set -- $(geometry $C "$c") $(geometry $B "$b"); CY=$2 BY=$6
		[ "$1 $3 $4" = "$5 $7 $8" ] && [ $((BY - CY)) -ge 0 ] && [ $((BY - CY)) -le 1 ] && break
		[ $i -lt 50 ] || { echo "the windows are not alike (x y width height, the C's and this one's): $*"; exit 1; }
		[ $((i % 10)) = 0 ] && DISPLAY=$B xdotool windowsize "$b" $3 $4 windowmove "$b" $1 $2
		i=$((i+1)); sleep .2
	done
	for x in $C $B; do DISPLAY=$x xdotool mousemove 1880 900; done
	sleep .7
}
stills() {
	echo -1 >"$d/step"; begin still.py "$d/step" WHO
	python3 "$here/compare.py" still "$d" 18 $C $B $CY $BY || rc=1
	echo 99 >"$d/step"; sleep .7
}
[ "$1" = move ] || stills
[ "$1" = still ] && { [ $rc = 0 ]; exit; }
rm -f "$term/data/smoothscroll.log"
begin move.py WHO "$d"
touch "$d/go"
"$d/grab" $C 20 $((CY + 111)) 600 26 >"$d/c.col" & g1=$!
"$d/grab" $B 20 $((BY + 111)) 600 26 >"$d/cb.col" & g2=$!
for k in c cb; do (
	export DISPLAY=$([ $k = c ] && echo $C || echo $B)
	i=0; while ! grep -q wheel "$d/phase_$k" 2>/dev/null && [ $i -lt 600 ]; do i=$((i+1)); sleep .02; done
	sleep .5; xdotool click --repeat 5 --delay 250 4; sleep 1; xdotool click --repeat 10 --delay 50 4; sleep 1; xdotool click --repeat 12 --delay 60 5
	sleep 1; xdotool key shift+Prior; sleep 1; xdotool key shift+Next; sleep 1; xdotool key shift+Next ) & done
wait $g1 $g2
sleep .8; cp "$term/data/smoothscroll.log" "$d/cb.log"; rm -f "$term/data/smoothscroll.log"
python3 "$here/compare.py" move "$d" || rc=1
[ $rc = 0 ] && echo "scroll in windows: the same" || echo "scroll in windows: DIFFERENT"
exit $rc
