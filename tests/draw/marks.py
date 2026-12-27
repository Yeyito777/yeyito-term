#!/usr/bin/env python3
"""marks.py FRAME.ppm WANT.z [set]: is the frame the one that was compared with
the C's window? Kept is the average colour of every 4 x 5 pixels, not a picture."""
import os, sys, zlib
import numpy as np
from PIL import Image
a = np.asarray(Image.open(sys.argv[1]).convert('RGB')).astype(float)
h, w = a.shape[0] // 5 * 5, a.shape[1] // 4 * 4
m = a[:h, :w].reshape(h // 5, 5, w // 4, 4, 3).mean(axis=(1, 3))
# Compare the same rounded averages we store. Means of 96.85 and 98.85
# differ by two, but comparing the first with the stored 99 would fail.
m = (m + .5).astype('u1')
name = os.path.basename(sys.argv[2])[:-2]
if len(sys.argv) > 3: open(sys.argv[2], 'wb').write(zlib.compress(np.array(m.shape[:2], '<i4').tobytes() + m.tobytes(), 9)); sys.exit()
raw = zlib.decompress(open(sys.argv[2], 'rb').read()); shape = tuple(np.frombuffer(raw[:8], '<i4'))
if shape != m.shape[:2]: sys.exit(f"{name}: the frame has another size")
d = abs(np.frombuffer(raw[8:], 'u1').reshape(m.shape) - m.astype('i2')).max(axis=2)
ys, xs = np.nonzero(d > 2)
if len(ys): sys.exit(f"{name}: {len(ys)} of {d.size} places differ, by up to {d.max():.0f}; first at pixel {xs[0] * 4}, {ys[0] * 5}")
print(f"{name}: {a.shape[1]} x {a.shape[0]}, as the C draws it")
