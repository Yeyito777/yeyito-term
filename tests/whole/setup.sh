#!/bin/sh
# What the tests need, made once and again only when something changed:
#   setup.sh DIR    DIR/st (the C), DIR/stref (the C, five known differences
#                   corrected), DIR/term (this one, compiled), DIR/demo and
#                   DIR/homec, DIR/homen (homes with the owner's shell, without his secrets)
set -eu
export TMPDIR=${WHOLE_TMP:-$HOME/.cache/st-whole-tmp}; mkdir -p "$TMPDIR"       # /tmp is small and shared
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../.." && pwd); d=$1; mkdir -p "$d"; d=$(cd "$d" && pwd)
cbang=${CBANG:-$HOME/Workspace/active-development/cbang/cbang}
commit=$(cd "$root" && git log -1 --format=%h -- c)
made="$commit $(cksum < "$here/setup.sh")"
the_c() {
    [ "$(cat "$d/st.commit" 2>/dev/null)" != "$made" ] || return 0
    rm -rf "$d/csrc"; mkdir -p "$d/csrc"; (cd "$root" && git archive "$commit:c") | tar -x -C "$d/csrc"
    make -C "$d/csrc" -j3 st > "$d/make.log" 2>&1 || { tail -20 "$d/make.log"; exit 1; }
    cp "$d/csrc/st" "$d/st"
    # 1. A half of a wide character left alone (its other half overwritten) was not
    # counted in the width of a background: all to the right of it moved a cell.
    # 2. The store of glyphs was emptied in the middle of a picture when it was full.
    # 3. With the colours reversed (ESC[?5h), painting the whole window left out
    # backgrounds of the usual background colour, though the window was then of the other.
    # 4. Such a half left alone was not painted at all: what was there before stayed.
    sed -i 's/} else if (gpucoloreq(runbg, bg)) {/} else if (runx + runw == cellx \&\& gpucoloreq(runbg, bg)) {/
            s/gpu\.atlas\([wh]\) = 1024;/gpu.atlas\1 = 4096;/
            s/gpucolor(defaultbg, dbg);/gpucolor(IS_SET(MODE_REVERSE) ? defaultfg : defaultbg, dbg);/
            /^gpudrawline(/,/^}/s/^\t\tif (g\.mode == ATTR_WDUMMY)$/\t\tif (g.mode == ATTR_WDUMMY \&\& (x == 0 || !(line[x-1].mode \& ATTR_WIDE)))\n\t\t\tgpubatchrect(\&gpu.bg, gpucellx(x), basey, gpucellx(x + 1) - gpucellx(x), rowh, dbg);\n&/' "$d/csrc/render/gpu.c"
    [ "$(grep -c 'runx + runw == cellx\|= 4096;\|defaultfg : defaultbg, dbg\|line\[x-1\]\.mode & ATTR_WIDE)))' "$d/csrc/render/gpu.c")" = 5 ] || { echo 'setup.sh: gpu.c is another one now'; exit 1; }
    # 5. As in tests/core/reference.py, scrolling the alternate screen in
    # less must not put its lines in shell history. See tests/core/grid.cbang.
    [ "$(grep -Fc 'if (copyhist) {' "$d/csrc/st.c")" = 2 ] || { echo 'setup.sh: st.c is another one now'; exit 1; }
    sed -i 's/if (copyhist) {/if (copyhist \&\& !IS_SET(MODE_ALTSCREEN)) {/' "$d/csrc/st.c"
    make -C "$d/csrc" -j3 st >> "$d/make.log" 2>&1 || { tail -20 "$d/make.log"; exit 1; }
    cp "$d/csrc/st" "$d/stref"; echo "$made" > "$d/st.commit"
}
the_c & c=$!
if [ ! -f "$d/term.built" ] || [ -n "$(find "$root/changeable" "$cbang" -newer "$d/term.built" -type f | head -1)" ]; then
    rm -rf "$d/term"; mkdir -p "$d/term/data"; cp -R "$root/changeable" "$d/term/"; touch "$d/term.start"
    "$cbang" build "$d/term" || { wait $c; exit 1; }
    mv "$d/term.start" "$d/term.built"
fi
if [ ! -d "$d/demo" ]; then
    git clone -q --no-tags "$root" "$d/demo"; git -C "$d/demo" checkout -q cb54ad2; git -C "$d/demo" checkout -q -B main
    git -C "$d/demo" remote remove origin
fi
# nvim's language server says things at another moment each time: here it says nothing.
mkdir -p "$d/bin"; for x in clangd lua-language-server pyright-langserver typescript-language-server; do printf '#!/bin/sh\nexec sleep 1000\n' > "$d/bin/$x"; chmod +x "$d/bin/$x"; done
for h in homec homen; do
    mkdir -p "$d/$h/.config" "$d/$h/.cache" "$d/$h/.local/share"
    [ ! -f "$HOME/.zshrc" ] || grep -v 'Sensitive\|keys\.sh\|bun/_bun' "$HOME/.zshrc" > "$d/$h/.zshrc"
    printf '[user]\n\tname = Demo\n\temail = demo@example.com\n[core]\n\tpager = less -R\n' > "$d/$h/.gitconfig"
done
wait $c
