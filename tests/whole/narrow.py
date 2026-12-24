"""In a tiling window manager a terminal gets narrower because another opens, and
wide again: is old text left at its right edge?
    narrow.py DIR c|n RUNS [none|line|all]
The program in it paints itself again after each resize, with 28 blank columns
at the right; the last word: how it wipes a row before that."""
import os, signal, subprocess, sys, time

import pair

D, which, runs, mode = os.path.abspath(sys.argv[1]), sys.argv[2], int(sys.argv[3]), (sys.argv + ['none'])[4]
signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
FILL = r'''
import sys, os, signal, time
def paint(*_):
    c, r = os.get_terminal_size()
    o = "\x1b[?2026h" + ("\x1b[0;48;2;0;0;20m\x1b[2J" if "MODE" == "all" else "")
    for y in range(r):
        o += f"\x1b[{y+1};1H" + ("\x1b[0m\x1b[2K" if "MODE" == "line" else "") + "\x1b[0;48;2;0;0;20;38;2;255;255;255m" + ("t#Xi" * 100)[:c - 28] + " " * 28
    sys.stdout.write(o + "\x1b[?2026l"); sys.stdout.flush()
sys.stdout.write("\x1b[?1049h\x1b[?25l"); signal.signal(signal.SIGWINCH, paint); paint()
while True: time.sleep(1)
'''.replace('MODE', mode)
START = [D + '/st'] if which == 'c' else pair.ours(D + '/term')
nest = 'narrow%s%d' % (which, os.getpid())
old, widths = [], set()
try:
    dpy = pair.desktop(nest)
    subprocess.run(['xprop', '-display', dpy, '-root', '-f', '_MOTIF_WM_HINTS', '32c', '-set', '_MOTIF_WM_HINTS', '0'])
    t = pair.Term(which, START, dpy, (0, 0), D + '/home' + which, None)
    t.place = lambda: None
    t.start(['python3', '-c', FILL])
    time.sleep(1.5)

    def look(wide):
        """Waits for the window to be wide or narrow and for the picture to rest; bright pixels in the 27 columns that are blank."""
        end = time.time() + 10
        while time.time() < end:
            g = t.w.get_geometry()
            if (g.width > 1500) == wide:
                break
            time.sleep(0.05)
        widths.add(g.width)
        t.size = (g.width, g.height)
        time.sleep(0.8)
        s = t.shot()
        assert (s[:, :400] > 200).any(), 'no text at all'
        return int((s[:, -27 * pair.CW:] > 60).any(2).sum())
    for k in range(runs):
        o = pair.Term(which, START, dpy, (0, 0), D + '/home' + which, None)
        o.place = lambda: None
        o.start(['sleep', '100'])
        old.append(look(False))
        o.stop()
        old.append(look(True))
    t.stop()
finally:
    pair.no_desktop(nest)
print(f'{which} {mode}: {sum(x > 0 for x in old[::2])} of {runs} times something old at the edge after getting narrower, {sum(x > 0 for x in old[1::2])} after wider (widths {sorted(widths)}, pixels {old})')
sys.exit(any(old))
