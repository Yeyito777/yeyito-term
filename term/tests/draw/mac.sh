#!/bin/sh
# The drawing in its macOS way, run here on Linux with the characters CoreText
# gave the C, against a picture the C's own renderer made there.
#   sh tests/draw/mac.sh DIR
# DIR has been filled on the Mac, without a window, in a checkout of the C st:
#   scene.py 80 24 DIR 2                       scene.ansi, runes.txt
#   macdump runes.txt font.mac                 (macdump.m says how to build it)
#   tests/macos_headless -c 80 -r 24 -t 1.4 -s 1 -o DIR -- sh -c 'stty raw -echo; cat scene.ansi; sleep 9'
#                                              shot-000.png; add setlocale() to its main, or wide characters are narrow
# The C's picture has no cursor, ours has: a box of 152 pixels differs.
set -eu
here=$(cd "$(dirname "$0")" && pwd); m=$(cd "$1" && pwd)
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
p=$m/prog
sh "$here/../prog.sh" "$p" "$here/ansi_main.cbang"
rm -rf "$p/changeable/text"; cp "$here/font_dumped.cbang" "$p/changeable/"
sed -i 's/^bool on_mac() {/bool on_mac() { return true; }\nbool on_mac_asked() {/' "$p/changeable/core/width.cbang"
sed -i 's/window_scale()/2.0/g' "$p"/changeable/draw/*.cbang
sed -i 's/"JetBrains Mono:[^"]*", 56/"SFMono-Regular:size=11", 22/' "$p/changeable/main.cbang"
python3 "$here/macfont.py" "$m/font.mac" "$p/data/font.bin"; cp "$m/scene.ansi" "$p/data/"
python3 -c "import struct, sys; from PIL import Image; open(sys.argv[2], 'wb').write(struct.pack('<3i', *Image.open(sys.argv[1]).size, 0))" "$m/shot-000.png" "$p/data/size.bin"
"$cbang" build "$p" > /dev/null
timeout 100 "$cbang" --headless --allow files,pty --fps 20 "$p" > "$m/log" 2>&1 & pid=$!
i=0; until "$cbang" gpu "$p" 2>/dev/null | grep -qE ' ([4-9]|[1-9][0-9]+) frames'; do sleep 0.1; i=$((i + 1)); [ $i -lt 600 ]; done
"$cbang" shot "$p" "$m/mine.ppm" > /dev/null; "$cbang" errors "$p" | grep -v '^no unc' || true
"$cbang" quit "$p" > /dev/null; wait $pid || true
python3 - "$m" <<P
import sys, numpy as np; from PIL import Image
a, b = (np.asarray(Image.open(f'{sys.argv[1]}/{n}').convert('RGB')).astype(int) for n in ('shot-000.png', 'mine.ppm'))
d = abs(a - b).max(2)
Image.fromarray(np.vstack([a, b, np.minimum(d * 4, 255)[:, :, None].repeat(3, 2)]).astype('uint8')).save(sys.argv[1] + '/pair.png')
print('pixels off by more than 1:', (d > 1).sum(), ' more than 8:', (d > 8).sum(), ' more than 40:', (d > 40).sum())
P
