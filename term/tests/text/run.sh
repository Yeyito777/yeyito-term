#!/bin/sh
# Every glyph of the fonts below, drawn by the C! code and by FreeType, must be
# the same bytes. Needs libfreetype. Fonts that are not installed are left out.
# And the font standing in for a character must be the one fontconfig gives.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
out=$(mktemp -d "${TMPDIR:-/tmp}/st-text.XXXXXX"); trap 'rm -rf "$out"' EXIT
cc -O1 $(pkg-config --cflags freetype2) -o "$out/ref" "$here/ref.c" $(pkg-config --libs freetype2)
job() { # LOOK FONT INDEX SIZES...
    look=$1; font=$2; index=$3; shift 3
    [ -f "$font" ] || { echo "not here: $font"; return 0; }
    for px in "$@"; do echo "$font $index $((px * 64)) $look 0 100000" >> "$out/jobs.txt"; done
}
part() { [ -f "$2" ] || { echo "not here: $2"; return 0; }; echo "$2 $3 $(($4 * 64)) $1 $5 $6" >> "$out/jobs.txt"; } # LOOK FONT INDEX SIZE FROM TO
. "$here/jobs.sh"
"$out/ref" "$out/jobs.txt" > "$out/ref.txt"
sh "$here/../prog.sh" "$out/prog" "$here/main.cbang" "$out/jobs.txt"
"$cbang" "$out/prog" --headless --fps 0 --allow files --ticks 100000 > "$out/log" 2>&1 || { cat "$out/log"; exit 1; }
cat "$out"/prog/data/out*.txt > "$out/mine.txt"
if cmp -s "$out/ref.txt" "$out/mine.txt"; then echo "text: $(wc -l < "$out/ref.txt") glyphs as FreeType draws them"
else echo "text: these differ (< FreeType, > here)"; diff "$out/ref.txt" "$out/mine.txt" | head -20; exit 1; fi

cc -O1 $(pkg-config --cflags fontconfig) -o "$out/stand" "$here/stand.c" $(pkg-config --libs fontconfig)
"$out/stand" > "$out/ref.txt" &
sh "$here/../prog.sh" "$out/prog2" "$here/stand.cbang"
"$cbang" check "$out/prog2" > "$out/log" 2>&1 || { cat "$out/log"; exit 1; }
timeout 60 "$cbang" "$out/prog2" --headless --allow files,pty --ticks 1000000 > "$out/log" 2>&1 || { echo "text: stand-ins: no answer"; cat "$out/log"; exit 1; }
wait
if cmp -s "$out/ref.txt" "$out/prog2/data/stand.txt"; then echo "text: $(wc -l < "$out/ref.txt") characters with the font fontconfig gives"
else echo "text: these differ (< fontconfig, > here)"; diff "$out/ref.txt" "$out/prog2/data/stand.txt" | head -20; exit 1; fi
