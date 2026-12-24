#!/bin/sh
# The installed C st and this one with the same program, size and keys, in a
# nested desktop, compared pixel by pixel. Opens windows, but only there:
#   dwm start NAME; NEST=NAME sh tests/draw/pair.sh OUT_DIR WxH "KEYS" [ST FLAGS]; dwm stop NAME
# KEYS are xdotool's words: "key shift+Escape sleep 0.2 key k". SHOW: the program
# to run, else the scene of scene.py. Out come c.png, n.png and pair.png: the
# C's, ours, and below how they differ. The outermost 2 pixels are not counted:
# the C leaves old colours in its border.
set -u
DISPLAY=$(dwm -e "$NEST" display | tr -d '\n'); export DISPLAY
D=$(cd "$(dirname "$0")" && pwd); T=$D/../..; CB=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
R=$1; w=${2%x*}; h=${2#*x}; keys=$3; shift 3
export ST_VIDEO_VOLUME=0
mkdir -p "$R/home/.config"; R=$(cd "$R" && pwd)
ln -sfn "$HOME/.config/fontconfig" "$R/home/.config/fontconfig"
cat > "$R/show.sh" <<S
#!/bin/sh
stty raw -echo; sleep 1.3; cd "$R"; mkdir -p \$\$; set -- \$(stty size)
python3 "$D/scene.py" \$2 \$1 \$\$ 2; cat \$\$/scene.ansi; rm -r \$\$; sleep 100
S
chmod +x "$R/show.sh"
start() { o=$1; shift; setsid "$@" > "$R/$o.log" 2>&1 & echo $! > "$R/$o.pid"; }
find() { id=''; i=0; while [ -z "$id" ] && [ $i -lt 200 ]; do sleep 0.05; id=$(xdotool search --class "stp$1$$" 2>/dev/null | tail -1); i=$((i+1)); done; echo "$id"; }
shot() { # OUT ID
	dwm -e "$NEST" window focus --window "$2" > /dev/null; xdotool windowfocus "$2"; sleep 0.15; [ -z "$keys" ] || xdotool $keys; sleep "${WAIT:-0.5}"
	eval "$(xdotool getwindowgeometry --shell "$2")"
	import -window root -crop "${WIDTH}x$HEIGHT+$X+$Y" +repage "$R/$1.png"
}
"$CB" build "$T" > /dev/null
HOME=$R/home start c /usr/local/bin/st -c stpc$$ -i -g 40x10 "$@" -e "${SHOW:-$R/show.sh}"
start n "$CB" --many --bare --hidden --allow pty,clipboard,files "$T" -- -c stpn$$ "$@" -g 40x10 -e "${SHOW:-$R/show.sh}"
c=$(find c); n=$(find n); m="windowmove $c 5 30 windowsize $c $w $h windowmove $n $((w+10)) 30 windowsize $n $w $h"
sleep 0.2; xdotool $m; sleep 0.3; xdotool $m mousemove 1910 1050; sleep 1.7
shot c "$c"; kill "$(cat "$R/c.pid")"; sleep 0.2; shot n "$n"; kill "$(cat "$R/n.pid")"
python3 - "$R" <<P
import sys, numpy as np; from PIL import Image
r = sys.argv[1]; a, b = (Image.open(f'{r}/{x}.png').convert('RGB') for x in 'cn')
if a.size != b.size: sys.exit(f'the C is {a.size}, this one {b.size}')
d = abs(np.asarray(a).astype(int) - np.asarray(b).astype(int)).max(2)
o = Image.new('RGB', (a.width * 2, a.height * 2)); o.paste(a, (0, 0)); o.paste(b, (a.width, 0))
o.paste(Image.fromarray(np.minimum(d * 4, 255).astype('uint8')), (0, a.height)); o.save(r + '/pair.png')
i = d[2:-2, 2:-2]; print(r.split('/')[-1], a.size, 'pixels off by more than 1:', (i > 1).sum(), ' more than 8:', (i > 8).sum(), ' more than 40:', (i > 40).sum())
P
