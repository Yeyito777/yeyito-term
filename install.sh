#!/bin/sh
# Install this terminal, or update an installed one: new windows start with this
# code at once, and open ones change to it without losing their programs.
#
#   install.sh            install or update; what was there before is kept
#   install.sh --back     put back what was there before
#   install.sh --try DIR  install below DIR instead, and touch nothing else
#
# CBANG is the cbang to install with it (default: the one of its checkout, or on the PATH).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cbang=${CBANG:-}
for c in "$HOME/Workspace/active-development/cbang/cbang" "$HOME/Desktop/cbang/cbang" "$(command -v cbang || true)"; do
    [ -n "$cbang" ] || [ ! -x "$c" ] || cbang=$c
done
home=$HOME/.local/share/st          # the program, its command, what was there before
app=$HOME/Applications/st.app
bin=/usr/local/bin
man=/usr/local/share/man/man1
back= try=
case "${1-}" in
    "") ;;
    --back) back=1 ;;
    --try) try=$(mkdir -p "$2" && cd "$2" && pwd); home=$try/share app=$try/st.app bin=$try/bin man=$try/man ;;
    *) sed -n '2,10s/^# \{0,1\}//p' "$0"; exit 1 ;;
esac
mac=; [ "$(uname -s)" = Darwin ] && mac=1
root() { if [ -w "$bin" ]; then "$@"; else sudo "$@"; fi; }
launchservices=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

put_app() {                         # put_app NEW.app: in the place of the one there
    mkdir -p "$(dirname "$app")"
    [ ! -d "$app" ] || [ -n "$try" ] || $launchservices -u "$app" || true
    rm -rf "${app:?}"
    ditto "$1" "$app"
    touch "$app"
    [ -n "$try" ] || $launchservices -f "$app"
}

if [ -n "$back" ]; then
    if [ -n "$mac" ]; then [ -d "$home/before/st.app" ] || { echo "nothing kept"; exit 1; }; put_app "$home/before/st.app"
    else [ -f "$home/before/st" ] || { echo "nothing kept"; exit 1; }; root rm -f "$bin/st"; root cp -p "$home/before/st" "$bin/st"; fi
    # the copies that wait for a next start; a lone one is told of without its name
    "$home/st" --cbang status "$home/term" 2>/dev/null | grep ' waits' | while read -r line; do
        case $line in "running "*) copy=$home/term ;; *) copy=${line%%: *} ;; esac
        "$home/st" --cbang quit "$copy"
    done
    echo "back to what was there before; terminals that are open stay as they are"
    exit 0
fi

[ -x "$cbang" ] || { echo "no cbang${cbang:+ at $cbang}: see README.md"; exit 1; }
"$cbang" check "$here" >/dev/null || { "$cbang" check "$here"; exit 1; }

# What was there before, once.
mkdir -p "$home/term" "$home/before" "$bin"
if [ -z "$try" ]; then
    if [ -n "$mac" ] && [ -d "$app" ] && [ ! -d "$home/before/st.app" ]; then ditto "$app" "$home/before/st.app"; fi
    if [ -z "$mac" ] && [ -f "$bin/st" ] && [ ! -L "$bin/st" ] && [ ! -f "$home/before/st" ]; then cp -p "$bin/st" "$home/before/st"; fi
fi

# Opt in once with ST_WARM_ZSH=1, or turn off with ST_WARM_ZSH=0.
# The spare sees the next launcher's environment only on being taken.
warm=$home/term/data/warm-zsh
if [ -z "$mac" ]; then
    case ${ST_WARM_ZSH:-auto} in
        0) rm -f "$warm" ;;
        1|auto)
            if [ "${ST_WARM_ZSH:-auto}" = 1 ] || [ -f "$warm" ]; then
                cc -O2 -Wall -Wextra "$here/scripts/st-zsh-check.c" -o "$home/st-zsh-check.new" -lcrypto
                mv -f "$home/st-zsh-check.new" "$home/st-zsh-check"
                mkdir -p "$home/term/data"
                printf '%s\0%s' "$home/st-zsh-check" "$HOME" > "$warm.new"
                mv -f "$warm.new" "$warm"
            fi ;;
        *) echo 'ST_WARM_ZSH must be 0 or 1' >&2; exit 1 ;;
    esac
fi

# The command: a copy of cbang under the name st, and what it starts with.
# cbang rejects the waiting copy if the launcher's inode has changed.
if [ ! -x "$home/st" ] || ! cmp -s "$cbang" "$home/st"; then
    cp "$cbang" "$home/st.new"
    mv -f "$home/st.new" "$home/st"
fi
start() {
    printf '%s\n' --many --spare --bare --hidden --allow pty,clipboard,files --class st-256color,st-256color "$home/term" --
    [ -z "$mac" ] || printf '%s\n' --helpers "$app/Contents/Resources/bin"
}
start > "$home/st.start.new"
mv -f "$home/st.start.new" "$home/st.start"

# The source, compiled before it takes its place: a terminal wanted meanwhile starts at once.
rm -rf "${home:?}/next"
mkdir -p "$home/next/tmp" "$home/term/binary"
cp -R "$here/changeable" "$home/next/changeable"
TMPDIR=$home/next/tmp "$home/st" --cbang build "$home/next"     # not /tmp, which can be full
for f in "$home"/next/binary/*.*; do case $f in *.lock) ;; *) mv -f "$f" "$home/term/binary/" ;; esac; done
[ ! -d "$home/term/changeable" ] || mv "$home/term/changeable" "$home/next/old"
mv "$home/next/changeable" "$home/term/changeable"
rm -rf "${home:?}/next"

if [ -n "$mac" ]; then
    rm -rf "${home:?}/st.app"
    c=$home/st.app/Contents
    mkdir -p "$c/MacOS" "$c/Resources/bin"
    cp "$home/st" "$c/MacOS/st"
    cp "$home/st.start" "$c/Resources/st.start"
    cp "$here/mac/Info.plist" "$c/Info.plist"
    cp "$here/mac/st.icns" "$c/Resources/st.icns"
    cp "$here/scripts/st-notify" "$here/scripts/st-save-cmd" "$here/scripts/st-shell-context.zsh" "$here/mac/st-aerospace-launch" "$c/Resources/bin/"
    chmod 755 "$c/Resources/bin/st-notify" "$c/Resources/bin/st-save-cmd" "$c/Resources/bin/st-aerospace-launch"
    codesign --force --deep --sign - "$home/st.app" 2>/dev/null
    put_app "$home/st.app"
    rm -rf "${home:?}/st.app"
else
    [ "$(readlink "$bin/st" 2>/dev/null)" = "$home/st" ] || root ln -sfn "$home/st" "$bin/st"
    # what programs look for beside it
    put() { cmp -s "$1" "$2" || { root mkdir -p "$(dirname "$2")"; root cp "$1" "$2"; root chmod "$3" "$2"; }; }
    put "$here/scripts/st-notify" "$bin/st-notify" 755
    put "$here/scripts/st-save-cmd" "$bin/st-save-cmd" 755
    put "$here/st.1" "$man/st.1" 644
    [ -n "$try" ] || tic -sx "$here/st.info" 2>/dev/null || echo "no terminfo entry: tic could not write it"
fi
# st-play, the video player, where the ffmpeg libraries are
if pkg-config --exists libavformat libavcodec libswscale libswresample libavutil 2>/dev/null; then
    make -s -C "$here/play"
    to=$bin; [ -z "$mac" ] || [ -n "$try" ] || to=$HOME/.local/bin
    cmp -s "$here/play/st-play" "$to/st-play" || { mkdir -p "$to"; bin=$to; root cp "$here/play/st-play" "$to/st-play"; }
fi

# Open terminals change over; one that waits for the next start does too.
if "$home/st" --cbang status "$home/term" >/dev/null 2>&1; then "$home/st" --cbang apply "$home/term"; fi
