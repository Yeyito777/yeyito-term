#!/usr/bin/env python3
"""Pictures over, under and between text, as escape sequences: whole, scaled,
cropped, moved by pixels, translucent, with text written over them later.
pics.py [CURSOR_ROW COLUMN]"""
import base64, sys, time, zlib
out = sys.stdout.buffer
def pic(i, w, h, f):
    raw = zlib.compress(b''.join(bytes(f(x, y)) for y in range(h) for x in range(w)))
    b = base64.b64encode(raw)
    for k in range(0, len(b), 4096):
        head = b'a=t,q=2,f=32,o=z,i=%d,s=%d,v=%d,' % (i, w, h) if k == 0 else b''
        out.write(b'\x1b_G' + head + b'm=%d;' % (k + 4096 < len(b)) + b[k:k + 4096] + b'\x1b\\')
def at(r, c, s=''): out.write(b'\x1b[%d;%dH' % (r, c) + s.encode())
def put(i, r_, c_, **k):
    at(r_, c_); out.write(b'\x1b_Ga=p,q=2,C=1,i=%d' % i + b''.join(b',%s=%d' % (a.encode(), v) for a, v in k.items()) + b'\x1b\\')
pic(1, 96, 64, lambda x, y: (x * 255 // 95, y * 255 // 63, 128, 255))
pic(2, 60, 60, lambda x, y: (255, 200, 40, max(0, 255 - ((x - 30) ** 2 + (y - 30) ** 2) * 255 // 900)))
pic(3, 7, 5, lambda x, y: (255, 0, 0, 255) if (x + y) % 2 else (0, 60, 255, 255))
for r in range(1, 20):
    at(r, 1, '\x1b[%dm' % (31 + r % 6) + 'row %02d the quick brown fox jumps over the lazy dog 0123456789' % r + ('\x1b[44m blue \x1b[0m' if r % 3 == 0 else '\x1b[0m'))
put(1, 2, 3)                                  # its own size
put(1, 2, 20, c=10, r=4)                      # scaled, over the text
put(1, 2, 34, c=6, r=6, z=-1)                 # under the text
put(1, 2, 44, c=12, r=4, z=-1073741825)       # under backgrounds too
put(2, 7, 2, z=5)                             # translucent
put(2, 8, 5, c=9, r=3, z=6)                   # over another one
put(3, 7, 18, c=12, r=4)                      # small, made large
put(1, 7, 34, x=20, y=10, w=40, h=30, c=9, r=3)
put(1, 7, 46, x=20, y=10, w=40, h=30, X=5, Y=7)
put(2, 12, 58, c=8, r=5, z=-1)
put(1, 13, 3, c=20, r=5)
put(1, 13, 30, c=20, r=5, z=3)
out.flush(); time.sleep(0.3)
at(14, 5, 'over'); at(15, 6, '\x1b[41mbg\x1b[0m'); at(16, 8, '\U0001F525'); at(17, 10, ' ')
at(15, 32, 'later \x1b[4mtext\x1b[0m')
if len(sys.argv) > 2: at(int(sys.argv[1]), int(sys.argv[2]))
out.flush()
