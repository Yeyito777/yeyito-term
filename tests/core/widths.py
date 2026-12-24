#!/usr/bin/env python3
"""The tables of changeable/core/width.cbang, from what wcwidth() answers.

    python3 widths.py          print them, and whether width.cbang has the same
    python3 widths.py ask      print this system's answers: widths1.txt is glibc's, widths2.txt macOS's
"""
import ctypes, locale, os, sys

here = os.path.dirname(os.path.abspath(__file__))
if sys.argv[1:] == ['ask']:
    print('#', locale.setlocale(locale.LC_CTYPE, 'en_US.UTF-8'))
    c = ctypes.CDLL(None)
    start, was = 0, c.wcwidth(0)
    for u in range(1, 0x110001):
        w = c.wcwidth(u) if u < 0x110000 else None
        if w != was:
            print('%x %x %d' % (start, u - 1, was))
            start, was = u, w
    sys.exit()
used = open(here + '/../../changeable/core/width.cbang').read()
for n, name in (1, 'Linux'), (2, 'macOS'):
    width = bytearray(0x20000)
    for line in open(here + '/widths%d.txt' % n):
        if line[0] != '#':
            a, b, w = line.split()
            for u in range(int(a, 16), min(int(b, 16) + 1, 0x20000)):
                width[u] = 1 if int(w) < 0 else int(w)
    for w in 0, 2:
        runs = []
        for u in range(0x20000):
            if width[u] == w:
                if runs and sum(runs[-1]) == u: runs[-1][1] += 1
                else: runs.append([u, 1])
        text = ' '.join('%x' % a + (',%x' % k if k > 1 else '') for a, k in runs)
        print('%s, %d wide (%s): %s' % (name, w, 'as in width.cbang' if '"%s"' % text in used else 'NOT in width.cbang', text))
