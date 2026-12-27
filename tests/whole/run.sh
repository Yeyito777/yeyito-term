#!/bin/sh
# The whole program against the C st, side by side in nested desktops: the same
# bytes, keys and mouse to both, and what they show compared pixel by pixel.
#   run.sh [DIR]     about 5 minutes; DIR keeps what is built (~/.cache/st-whole)
# Needs dwm-cli, Xephyr, xdotool, python-xlib, numpy and PIL. What differs is
# written down in DIR/out as pictures: the C, this one, the difference.
#
#   whole.py DIR play|live [NAME...]   recordings and tables; real programs
#   whole.py DIR record NAME           a session (sessions.py) in the C, into rec/
#   whole.py DIR reduce NAME STEP      the fewest bytes that still differ
#   fast.py, windows.py, narrow.py, starts.py    see their first lines
#   speed.py DIR                       how fast both are, for a quiet machine
# CONTROL=1 whole.py ... compares the C with itself: what differs then is the
# programs' own doing. SLOW=3 waits longer (it already does on a busy machine). CBANG names
# another cbang. To record: vttest as DIR/vttest, and for the browser a
# vimbrowser-tuid with VBT_HOME=DIR/browser.
set -u
here=$(cd "$(dirname "$0")" && pwd); d=${1:-$HOME/.cache/st-whole}
export TMPDIR=${WHOLE_TMP:-$HOME/.cache/st-whole-tmp}; mkdir -p "$TMPDIR" "$d/out"
nice sh "$here/setup.sh" "$d" || exit 1
bad=0
try() {                         # try SECONDS NAME COMMAND...: beside the others, a few seconds later than the last
    sleep "$1"; n=$2; x=$3; shift 3
    nice timeout 280 python3 -B "$here/$x" "$d" "$@" > "$d/out/$n.log" 2>&1 || { echo "== $n"; cat "$d/out/$n.log"; return 1; }
    grep -h 'the same' "$d/out/$n.log" | grep -v '^the whole'
}
group() { for p in $jobs; do wait "$p" || bad=1; done; jobs=; }
jobs=
try 0 nvim whole.py live nvim & jobs="$jobs $!"
try 4 zsh whole.py live zsh zoom & jobs="$jobs $!"
try 8 pagers whole.py live less diff fzf & jobs="$jobs $!"
try 12 nav whole.py live vim_nav nvim_mouse & jobs="$jobs $!"
group
try 0 tables whole.py play boxes colours answers pictures & jobs="$jobs $!"
try 4 letters whole.py play letters-20 letters-250 letters-2010 letters-2460 letters-3041 emoji-1f300 emoji-1f680 emoji-joined-ones & jobs="$jobs $!"
try 8 recorded whole.py play exocortex browser htop vttest & jobs="$jobs $!"
try 12 random whole.py play random1 & jobs="$jobs $!"
group
try 0 windows windows.py & jobs="$jobs $!"
try 4 fast fast.py 4 & jobs="$jobs $!"
if command -v Xvfb >/dev/null; then
    try 0 restore restore.py & jobs="$jobs $!"
    try 0 resize resize.py & jobs="$jobs $!"
fi
if command -v Xvfb >/dev/null && command -v setxkbmap >/dev/null; then
    try 0 compose compose.py & jobs="$jobs $!"
fi
if command -v Xvfb >/dev/null && command -v xclip >/dev/null; then
    try 0 paste paste.py & jobs="$jobs $!"
fi
group
[ $bad = 0 ] && echo 'the whole: the same as the C'
exit $bad
