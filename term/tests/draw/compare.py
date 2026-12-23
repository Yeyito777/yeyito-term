#!/usr/bin/env python3
"""compare.py C.png X Y MINE.ppm [CELLW CELLH]: how the C's window (at X, Y of a
screenshot) and ours differ: how many pixels, by how much, and in which cells."""
import sys
from collections import Counter
import numpy as np
from PIL import Image
b = np.asarray(Image.open(sys.argv[4]).convert('RGB')).astype(int)
x, y = int(sys.argv[2]), int(sys.argv[3])
root = np.asarray(Image.open(sys.argv[1]).convert('RGB')).astype(int)
def cut(dx, dy): return root[max(0, y + dy):, max(0, x + dx):][:b.shape[0], :b.shape[1]]
# a window manager's border may be counted in or not
a = min((cut(dx, dy) for dx in (0, 1, -1) for dy in (0, 1, -1) if cut(dx, dy).shape == b.shape), key=lambda c: (abs(c - b) > 8).sum())
d = abs(a - b).max(axis=2)
print("pixels that differ:", (d > 0).sum(), "by more than 1:", (d > 1).sum(), "more than 8:", (d > 8).sum(), "most:", d.max())
if len(sys.argv) > 6:
    cw, ch = float(sys.argv[5]), float(sys.argv[6])
    ys, xs = np.nonzero(d > 1)
    for (r, c), n in Counter(zip(((ys - 2) / ch).astype(int), ((xs - 2) / cw).astype(int))).most_common(24): print(f"row {r} col {c}: {n}")
Image.fromarray(np.vstack([a, b, np.clip(d * 8, 0, 255)[:, :, None].repeat(3, 2)]).astype('uint8')).save(sys.argv[4] + '.png')
