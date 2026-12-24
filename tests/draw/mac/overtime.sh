#!/bin/sh
# The C st and ours, one window each at the same time, shown the same recording:
#   overtime.sh RECORDING OUT_DIR EVERY COLSxROWS       pictures OUT_DIR/N.c.png and N.n.png
# In a turn of its own; ST, CB and TERM_DIR say where the programs are.
rec=$1 d=$2 every=$3 size=$4; here=$(cd "$(dirname "$0")" && pwd)
rm -rf "$d"; mkdir -p "$d"
export PATH=/opt/homebrew/bin:$PATH SDL_AUDIODRIVER=dummy CBANG_TEST_PASTEBOARD=stdrawtest
ids() { aerospace list-windows --monitor all --format '%{window-id}'; }
one() { # NAME CMD...: its window's id in $id
	n=$1; shift; before=$(ids)
	aerospace spawn --workspace cbtest -- /bin/sh -c "echo \$\$ > $d/$n.pid; exec $* > $d/$n.log 2>&1" &
	id=''; i=0
	while [ -z "$id" ] && [ $i -lt 80 ]; do sleep 0.1; i=$((i+1)); for w in $(ids); do echo "$before" | grep -qx "$w" || id=$w; done; done
}
echo "focused before: $(aerospace list-workspaces --focused)"
one c "$ST" -T stdraw-c -g "$size" -e python3 "$here/play.py" "$rec" "$d" c "$every"; c=$id
one n "$CB" --bare --many --hidden --allow pty,clipboard,files --class st "$TERM_DIR" -- -T stdraw-n -g "$size" -e python3 "$here/play.py" "$rec" "$d" n "$every"; n=$id
k=start
while :; do
	i=0; until [ -e "$d/c.$k" ] && [ -e "$d/n.$k" ] || [ $i -gt 700 ]; do sleep 0.05; i=$((i+1)); done
	[ $i -le 700 ] || { echo "no $k"; break; }
	if [ $k = start ]; then echo "windows $c $n, $(cat "$d/c.size") and $(cat "$d/n.size")"; : > "$d/go.start"; k=1; continue; fi
	sleep 0.6; screencapture -x -o -l"$c" "$d/$k.c.png"; screencapture -x -o -l"$n" "$d/$k.n.png"
	: > "$d/go.$k"; sleep 0.1; [ -e "$d/c.end" ] && break; k=$((k+1))
done
ps -o rss=,time= -p "$(cat "$d/c.pid")" "$(cat "$d/n.pid")"
kill "$(cat "$d/c.pid")" "$(cat "$d/n.pid")"; sleep 0.3; grep -h -v "^cbang: \(running\|stopped\)" "$d"/*.log | tail -5
echo "focused after: $(aerospace list-workspaces --focused); $k pictures"
