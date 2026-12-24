#!/usr/bin/env python3
"""What a window shows from its first moment on (macOS): opening.py OUT WORKSPACE CMD...
Starts CMD through AeroSpace on WORKSPACE, finds its window, and pictures that
window alone as often as it can for 1.2 s. Prints every change: the time since
the start, place, size, alpha, and the colour at five places. OUT.N.ppm are the
first pictures that differ."""
import ctypes as C, os, subprocess, sys, time, zlib
cg = C.CDLL('/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics')
cf = C.CDLL('/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation')
class Rect(C.Structure): _fields_ = [(n, C.c_double) for n in 'xywh']
def f(lib, name, res, *args): g = getattr(lib, name); g.restype = res; g.argtypes = args; return g
P, I, L = C.c_void_p, C.c_uint32, C.c_long
info = f(cg, 'CGWindowListCopyWindowInfo', P, I, I)
picture = f(cg, 'CGWindowListCreateImage', P, Rect, I, I, I)
width, height, row = (f(cg, 'CGImageGet' + n, C.c_size_t, P) for n in ('Width', 'Height', 'BytesPerRow'))
provider = f(cg, 'CGImageGetDataProvider', P, P); data = f(cg, 'CGDataProviderCopyData', P, P)
size, ptr = f(cf, 'CFDataGetLength', L, P), f(cf, 'CFDataGetBytePtr', P, P)
count, at = f(cf, 'CFArrayGetCount', L, P), f(cf, 'CFArrayGetValueAtIndex', P, P, L)
get, release = f(cf, 'CFDictionaryGetValue', P, P, P), f(cf, 'CFRelease', None, P)
number, text = f(cf, 'CFNumberGetValue', C.c_bool, P, L, P), f(cf, 'CFStringCreateWithCString', P, P, C.c_char_p, I)
rect = f(cg, 'CGRectMakeWithDictionaryRepresentation', C.c_bool, P, C.POINTER(Rect))
key = {k: text(None, k.encode(), 0x08000100) for k in ('kCGWindowNumber', 'kCGWindowAlpha', 'kCGWindowBounds', 'kCGWindowLayer', 'kCGWindowIsOnscreen')}
def num(d, k):
    p, v = get(d, key[k]), C.c_double(0)
    if p: number(p, 13, C.byref(v))
    return v.value
def windows():
    a, out = info(0, 0), {}
    for i in range(count(a)):
        d, r = at(a, i), Rect()
        if num(d, 'kCGWindowLayer') != 0: continue
        rect(get(d, key['kCGWindowBounds']), C.byref(r))
        out[int(num(d, 'kCGWindowNumber'))] = (int(r.x), int(r.y), int(r.w), int(r.h), round(num(d, 'kCGWindowAlpha'), 2))
    release(a); return out
NULL = Rect(float('inf'), float('inf'), 0, 0)
def shot(i):
    m = picture(NULL, 8, i, 1 | 8)
    if not m: return None
    w, h, r = width(m), height(m), row(m); d = data(provider(m)); b = C.string_at(ptr(d), size(d)); release(d); release(m)
    return w, h, r, b
def pixel(s, x, y):
    w, h, r, b = s; o = int(y * (h - 1)) * r + int(x * (w - 1)) * 4; return '%02x%02x%02x/%02x' % (b[o + 2], b[o + 1], b[o], b[o + 3])
out, space, cmd = sys.argv[1], sys.argv[2], sys.argv[3:]
before = set(windows()); start = time.time()
subprocess.Popen(['aerospace', 'spawn', '--workspace', space, '--', *cmd], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
seen, last, n, shots, end = {}, {}, 0, 0, start + 6
first = None
while time.time() < end:
    now = windows(); t = time.time()
    for i, w in now.items():
        if i in before: continue
        if first is None: first = t; end = t + 1.2; print('window after %.0f ms' % ((t - start) * 1000))
        s = shot(i); shots += 1; took = time.time()
        what = (w, zlib.crc32(s[3]) if s else None)
        if last.get(i) == what: continue
        last[i] = what
        print('%6.1f ms  window %d  %s' % ((t - first) * 1000, i, w), '%dx%d' % s[:2] if s else 'no picture',
              ' '.join(pixel(s, x, y) for x, y in ((.02, .5), (.5, .02), (.5, .5), (.98, .5), (.5, .98))) if s and s[0] > 9 else '', '(+%.1f)' % ((took - t) * 1000))
        if s and s[0] > 9 and n < 12:
            w_, h_, r, b = s; o = bytearray(w_ * h_ * 3)
            for y in range(h_):
                l = b[y * r:y * r + w_ * 4]
                for c in range(3): o[y * w_ * 3 + c:(y + 1) * w_ * 3:3] = l[2 - c::4]
            open('%s.%d.ppm' % (out, n), 'wb').write(b'P6 %d %d 255\n' % (w_, h_) + o); n += 1
print(shots, 'pictures')
