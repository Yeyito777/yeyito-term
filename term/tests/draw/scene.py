#!/usr/bin/env python3
"""A screen full of what a terminal can show, twice: as escape sequences for the
C st and as cells for the C! one. scene.py COLS ROWS OUT_DIR [CURSOR_SHAPE]"""
import random, struct, sys, unicodedata
cols, rows, out = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
shape = int(sys.argv[4]) if len(sys.argv) > 4 else 2
random.seed(7)
BOLD, FAINT, ITALIC, UNDER, REV, INVIS, STRUCK, WIDE, WDUMMY = 1, 2, 4, 8, 32, 64, 128, 512, 1024
SGR = {BOLD: 1, FAINT: 2, ITALIC: 3, UNDER: 4, REV: 7, INVIS: 8, STRUCK: 9}
DFG, DBG = 256, 257
grid = [[(32, 0, DFG, DBG)] * cols for _ in range(rows)]
def put(x, y, s, mode=0, fg=DFG, bg=DBG):
    for ch in s:
        u = ord(ch); w = 2 if unicodedata.east_asian_width(ch) in 'WF' else 1
        if x + w > cols or y >= rows: return x
        grid[y][x] = (u, mode | (WIDE if w == 2 else 0), fg, bg)
        if w == 2: grid[y][x + 1] = (0, WDUMMY, fg, bg)
        x += w
    return x
rgb = lambda r, g, b: 1 << 24 | r << 16 | g << 8 | b
put(0, 0, "The quick brown fox jumps over the lazy dog 0123456789 {}[]()<>|\\/~^`'\"@#$%&*_-+=")
for i, m in enumerate([0, BOLD, FAINT, ITALIC, BOLD | ITALIC, UNDER, STRUCK, REV, INVIS, REV | FAINT, BOLD | FAINT, UNDER | STRUCK]):
    put(i * 8, 1, "Agjy|_W", m); put(i * 8, 2, "Agjy|_W", m, 1 + i % 7, DBG); put(i * 8, 3, "Agjy|_W", m, rgb(255, 128, 9 * i), 17 + 20 * i)
for i in range(256): put(i % cols, 4 + i // cols, "x" if i % 3 else " ", 0, (i * 7) % 256, i)
y = 4 + 255 // cols + 1
x = put(0, y, "┌─┬─┐│║═╬╔╗╚╝▀▄█▌▐░▒▓▁▂▃▅▆▇▏▎▍▋▊▉⣿⠿⡇"); put(x, y, "▀▄█▀▄█" * 4, 0, rgb(200, 30, 90), rgb(20, 90, 160))
put(0, y + 1, "└─┴─┘▀▀▀▄▄▄███", BOLD, 2); put(20, y + 1, "日本語 한국어 中文 wide", UNDER, 3); put(50, y + 1, "日本", REV | STRUCK, 5)
put(0, y + 2, "😀🚀🌊🔥 ✓✗☃★➜ éèüñßøæ ΑΒΓΔ αβγδ Привет →←↑↓⇒ ∀∃∑∫≠≤≥ …—–“”")
put(70, y + 2, "🚀x😀", 0, DFG, 88)
for yy in range(y + 3, rows - 1):
    for xx in range(cols):
        m = 0
        for b in (BOLD, FAINT, ITALIC, UNDER, REV, INVIS, STRUCK):
            if random.random() < .1: m |= b
        pick = lambda d: d if random.random() < .4 else random.choice([random.randrange(256), rgb(*[random.randrange(256) for _ in range(3)])])
        grid[yy][xx] = (ord(random.choice("abcdefgXYZ0129 .,;~jQ_|▀▄█─│")), m, pick(DFG), pick(DBG))
cx, cy = 4, rows - 2
def col(c, base):
    if c in (DFG, DBG): return str(base + 9)
    if c >> 24: return f"{base+8};2;{c>>16&255};{c>>8&255};{c&255}"
    return f"{base+8};5;{c}"
o = ["\x1b[?7l\x1b[2J"]
for y in range(rows):
    for x in range(cols):
        u, m, f, b = grid[y][x]
        if m == WDUMMY: continue
        s = ';'.join(['0'] + [str(v) for k, v in SGR.items() if m & k] + [col(f, 30), col(b, 40)])
        o.append(f"\x1b[{y+1};{x+1}H\x1b[{s}m{chr(u)}")
o.append(f"\x1b[0m\x1b[{shape} q\x1b[{cy+1};{cx+1}H")
open(out + '/scene.ansi', 'w').write(''.join(o))
open(out + '/scene.bin', 'wb').write(struct.pack('<5i', cols, rows, cx, cy, shape) + b''.join(struct.pack('<4i', *c) for r in grid for c in r))
open(out + '/runes.txt', 'w').write(' '.join(str(u) for u in sorted({c[0] for r in grid for c in r} | set(range(32, 127)) | {0x2603})))
