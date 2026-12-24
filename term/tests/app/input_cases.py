"""Events for the key and mouse test: input_cases.py FILE COUNT SEED [mac].
16 little-endian ints each: what (0 the window's size, 1 key, 2 key up, 3 button,
4 button up, 5 motion, 6 modifiers, 7 focus), win.mode, flags (1 other screen,
2 navigation, 4 forced, 8 navigation takes the key, 16 command line open, 32 macOS),
keysym or button, state, x, y, view shift in thousandths, time, the length of
the key's text, its bytes."""
import random, re, struct, sys, os

path, count, seed = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
mac = len(sys.argv) > 4
rnd = random.Random(seed)
here = os.path.dirname(os.path.abspath(__file__))
syms = {}
for line in open(here + '/../../changeable/keysyms.cbang'):
    m = re.match(r'const int (XK_\w+) = (\w+);', line)
    if m:
        syms[m[1]] = int(m[2], 0)
special = sorted(set(syms.values()))
MODES = [4, 8, 16, 256, 512, 1024, 8192, 16384, 32768, 65536, 131072, 262144, 524288, 4194304]
MODS = [1, 2, 4, 8, 16, 64]
if mac:
    MODES.remove(1024)          # the C for macOS sends option+b as b in 8-bit mode; the C! as on Linux
size = None


def some(bits, p):
    v = 0
    for b in bits:
        if rnd.random() < p:
            v |= b
    return v


def mac_text(sym, state):
    named = {0xff0d: 13, 0xff8d: 13, 0xff09: 9, 0xff08: 127, 0xff1b: 27, 0xffff: 127}
    if sym in named:
        return bytes([named[sym]])
    if sym < 128 and sym >= 32:
        return bytes([sym & 31 if state & 12 == 4 and (sym >= 64 and sym not in (96, 126)) else sym])
    return text_of(sym, 0)


def text_of(sym, state):
    named = {0xff0d: 13, 0xff8d: 13, 0xff09: 9, 0xff08: 8, 0xff1b: 27, 0xffff: 127}
    if sym in named:
        return bytes([named[sym]])
    if 0xffaa <= sym <= 0xffb9 or sym == 0xffbd:
        return bytes([sym & 127])
    if sym < 128 and sym >= 32:
        return bytes([sym & 31 if state & 4 and sym >= 64 else sym])
    if sym < 0x100 and sym >= 0xa0:
        return chr(sym).encode()
    if sym & 0xff000000 == 0x01000000 and sym & 0xffffff < 0x110000:
        return chr(sym & 0xffffff).encode()
    return b''


out = bytearray()
now = 0
mode, flags = 0, 0
for i in range(count):
    if i == 0 or rnd.random() < 0.005:
        cw, ch, b = rnd.randint(5, 20), rnd.randint(9, 40), rnd.choice([2, 2, 4])
        w, h = rnd.randint(30, 2600), rnd.randint(30, 1700)
        tw, th = max(1, (w - 2 * b) // cw) * cw, max(1, (h - 2 * b) // ch) * ch
        if mac:
            cw, ch, b, w, h = 20, 40, 0, w // 20 * 20 + 20, h // 40 * 40 + 40
            tw, th = w, h
        size = (w, h)
        out += struct.pack('<16i', 0, w, h, tw, th, cw, ch, b, *[0] * 8)
    if rnd.random() < 0.3:
        mode = some(MODES, rnd.choice([0, 0.1, 0.3])) | rnd.choice([0, 2])
        if rnd.random() < 0.03:
            mode |= 64
        flags = rnd.choice([0, 0, 0, 1, 1, 2, 6, 10, 14, 16, 3])
    what = rnd.choices([1, 2, 3, 4, 5, 6, 7], [50, 6, 12, 12, 18, 5, 2])[0]
    state = some(MODS, rnd.choice([0, 0.15, 0.4]))
    if rnd.random() < 0.2:
        state |= 5
    x, y = (rnd.randint(-20, size[0] + 20), rnd.randint(-20, size[1] + 20))
    if mac:
        x, y = rnd.randrange(size[0]), rnd.randrange(size[1])
    now += 601 if mac else rnd.choice([1, 30, 150, 299, 301, 700])
    key, text = 0, b''
    if what <= 2:
        r = rnd.random()
        key = rnd.choice(special) if r < 0.5 else rnd.randint(32, 126) if r < 0.85 else \
            rnd.randint(0xa0, 0xff) if r < 0.92 else 0x01000000 | rnd.choice([0x416, 0x20ac, 0x1f600, 0x3042])
        if mac and state & 64 and key == 97:
            key = 98            # command+a is a menu's
        if mac and mode & 4 and mode & 131072 and key == 0xff8d:
            key = 0xff0d        # in application keypad mode with num lock (it starts without) the C for macOS loses the keypad's Enter; the C! sends Return as on Linux
        text = (mac_text if mac else text_of)(key, state)
        if not mac and what == 2 and rnd.random() < 0.7:
            text = b''
    elif what <= 4:
        key = rnd.choice([1, 1, 1, 2, 3, 4, 5] if mac else [1, 1, 1, 2, 3, 4, 5, 6, 7, 8, 9, 12])
    elif what == 7:
        key = rnd.randint(0, 1)
    if mac and what == 7:
        what = 6
    shift = 1000000 * rnd.choice([0, 0, 1, 2]) if mac else rnd.choice([0, 0, 0, rnd.randint(-3000, 3000)])
    out += struct.pack('<16i', what, mode, flags | 32 * mac, key, state, x, y, shift, now, len(text), *(list(text) + [0] * 6)[:6])
open(path, 'wb').write(out)
