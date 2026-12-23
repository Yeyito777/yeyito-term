#!/usr/bin/env python3
"""macfont.py FONT.mac FONT.bin: what macdump.m took from CoreText as the test's
font.cbang reads it: whole places, the fractions drawn into the characters."""
import struct, sys
from math import floor
import numpy as np
b = open(sys.argv[1], 'rb').read()
asc, desc, lead, cw, ch = struct.unpack('<5d', b[:40]); n, = struct.unpack('<i', b[64:68]); at = 68
fix = lambda v: int(round(v * 65536))
head = struct.pack('<8i', n, fix(11), *[fix(v) for v in (asc, desc, cw)] * 2)
recs, data = b'', b''
def shifted(p, fx, fy):             # p moved right and down by a fraction, linear
    q = np.zeros((p.shape[0] + 1, p.shape[1] + 1, 4)); h, w = p.shape[:2]
    for dy, dx, k in ((0, 0, (1 - fx) * (1 - fy)), (0, 1, fx * (1 - fy)), (1, 0, (1 - fx) * fy), (1, 1, fx * fy)): q[dy:dy + h, dx:dx + w] += p * k
    return q
for _ in range(n):
    rune, style, count = struct.unpack('<3i', b[at:at + 12]); at += 12; parts = []; colour = 0
    for _ in range(count):
        x, y, left, top, iw, ih = struct.unpack('<6d', b[at:at + 48]); w, h, col = struct.unpack('<3i', b[at + 48:at + 60]); at += 60
        if not w or not h: continue
        p = np.frombuffer(b, 'u1', w * h * 4, at).reshape(h, w, 4)[:, :, [2, 1, 0, 3]].astype(float); at += w * h * 4
        if col: colour = 1; parts.append((0, 0, p[2:-2, 2:-2])); continue
        px, py = x + left, asc - floor(asc) + y * -1 - top        # from the pen and the whole baseline, y down
        parts.append((floor(px), floor(py), shifted(p, px - floor(px), py - floor(py))))
    if parts:
        l = min(p[0] for p in parts); t = min(p[1] for p in parts)
        r = max(p[0] + p[2].shape[1] for p in parts); e = max(p[1] + p[2].shape[0] for p in parts)
        o = np.zeros((e - t, r - l, 4))
        for x, y, p in parts: v = o[y - t:y - t + p.shape[0], x - l:x - l + p.shape[1]]; v[:] = np.maximum(v, p)
        o = (o + .5).astype('u1')
    else: l = t = 0; o = np.zeros((0, 0, 4), 'u1')
    recs += struct.pack('<8i', rune | style << 21, o.shape[1], o.shape[0], l, -t, colour, len(data), 0)
    data += o.tobytes() if colour else o[:, :, 3].tobytes()
open(sys.argv[2], 'wb').write(head + recs + data)
