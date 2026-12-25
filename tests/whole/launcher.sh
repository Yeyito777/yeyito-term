#!/bin/sh
# A Linux source update with the same cbang should use the copy that waited.
# Only the command-writing part of install.sh, in an empty directory.
set -eu
here=$(cd "$(dirname "$0")/../.." && pwd)
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
home=$(mktemp -d)
mac=
term=$home/term
mkdir -p "$term/changeable"
sed -n '/^# The command:/,/^# The source,/p' "$here/install.sh" > "$home/command"
write_command() { . "$home/command"; }
write_command
test -x "$home/st"
export CBANG_TEST_SPARE=1
trap '"$cbang" quit "$term" >/dev/null 2>&1 || :; rm -rf "$home"' EXIT
cat > "$term/changeable/main.cbang" <<'MAIN'
bool warm;
void init() {
    warm = spare();
    if (warm && false) { quit(); }     // the replacement spare exits on its own
}
void tick() {
    if (spare()) { tick_wait(-1); return; }
    print(warm ? "warm" : "cold");
    quit();
}
MAIN
run() { "$home/st" --cbang --headless --many "$1" "$term"; }
"$cbang" build "$term"
run --spare-waits >"$home/log" 2>&1 & first=$!
n=0
until "$cbang" status "$term" 2>/dev/null | grep -q ' waits'; do
    n=$((n+1))
    [ "$n" -lt 100 ] || { cat "$home/log"; exit 1; }
    sleep 0.05
done
write_command
sed 's/warm && false/warm/' "$term/changeable/main.cbang" > "$home/new"
mv "$home/new" "$term/changeable/main.cbang"
"$cbang" apply "$term"
run --spare > "$home/result"
wait "$first"
cat "$home/result"
grep -q '^warm$' "$home/result"
