"""Windows of both terminals in a tiling desktop: opened and closed quickly,
hidden with their workspace, floating and tiled. After each step the places,
sizes, focus and what is on the screen have to be the same.
    windows.py DIR"""
import os, signal, subprocess, sys, time

import numpy as np
import pair

D = os.path.abspath(sys.argv[1])
signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
START = {'c': [D + '/stref'], 'n': pair.ours(D + '/term')}
# (on a busy machine the C starts the program before its terminal has a size)
SHOW = 'printf "\\033[1;44m window %s\\033[m\\r\\n"; while [ "$(stty size)" = "0 0" ]; do sleep 0.05; done; stty size; cat'
os.makedirs(D + '/out', exist_ok=True)
BACK = np.array([0, 5, 15])
nest = 'windows%d' % os.getpid()


class Desk:
    def __init__(self, w):
        self.w, self.name, self.ps = w, nest + w, []
        self.dpy = pair.desktop(self.name)
        self.env = dict(os.environ, DISPLAY=self.dpy, HOME=D + '/home' + w)
        subprocess.run(['xprop', '-display', self.dpy, '-root', '-f', '_MOTIF_WM_HINTS', '32c', '-set', '_MOTIF_WM_HINTS', '0'])
        self.t = pair.Term(w, [], self.dpy, (0, 0), D + '/home' + w, None)

    def open(self, n, *more, wait=True):
        before = len(self.t.windows())
        self.ps.append(subprocess.Popen(START[self.w] + ['-T', f'win {n}', *more, '-e', 'sh', '-c', SHOW % n], env=self.env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True))
        self.ps[-1].n = n
        end = time.time() + 20
        while wait and len(self.t.windows()) <= before and time.time() < end:
            time.sleep(0.02)

    def close(self, k):
        p = self.ps.pop(k)
        os.killpg(p.pid, signal.SIGTERM)
        p.wait(10)

    def number(self, i):
        """Which of the windows opened here this is: by its process."""
        try:
            g = os.getpgid(int(self.t.x('getwindowpid', i)))
        except (ValueError, OSError):
            return 0
        return next((p.n for p in self.ps if p.pid == g), 0)

    def state(self):
        """Number, title, place and size of each window in sight, and which has the keyboard."""
        out = []
        for i in self.t.windows():
            g = self.t.x('getwindowgeometry', '--shell', i).split('\n')
            out.append((self.number(i), self.t.x('getwindowname', i), *g[1:5]))
        f = self.t.x('getwindowfocus')
        return sorted(out), self.number(f) if f else 0

    def shot(self):
        g = self.t.root.get_geometry()
        i = self.t.root.get_image(0, 24, g.width, g.height - 24, pair.X.ZPixmap, 0xffffffff)
        return np.frombuffer(i.data, np.uint8).reshape(g.height - 24, g.width, 4)[:, :, 2::-1].astype(np.int16)


bad = 0
ds = []
try:
    ds = [Desk('c'), Desk('n')]

    def step(name, f):
        global bad
        began = time.time()
        for d in ds:
            f(d)
        end = time.time() + 8
        while time.time() < end:
            a, b = (d.state() for d in ds)
            if a == b:
                p, q = (d.shot() for d in ds)
                # black columns the C leaves when a window grows, where ours has the background
                q = np.where(((p == 0).all(2) & (q == BACK).all(2))[:, :, None], p, q)
                off = int((np.abs(p - q).max(2) > pair.TOL).sum())
                if off < 60:            # the bar's and the borders' own
                    print(f'{name}: the same, {len(a[0])} windows, keyboard: {a[1] or "none"}, {time.time() - began:.1f} s', flush=True)
                    return
            else:
                off = 'not compared'
            time.sleep(0.2)
        bad += 1
        if a == b:
            pair.picture(p, q, np.abs(p - q).max(2), f"{os.environ.get('OUT', D + '/out')}/windows-{name.replace(' ', '-')}.png")
            ys, xs = np.nonzero(np.abs(p - q).max(2) > pair.TOL)
            off = f'{off}, rows {ys.min()}-{ys.max()}, columns {sorted(set(xs))[:12]}'
        print(f'{name}: DIFFERENT (pixels: {off})\n    C  {a}\n    C! {b}', flush=True)
    key = lambda *k: (lambda d: d.t.x('key', *k))
    step('one opens', lambda d: d.open(1))
    step('two more', lambda d: (d.open(2), d.open(3)))
    step('typed', lambda d: d.t.x('type', '--delay', 60, 'hello'))
    step('the first closes', lambda d: d.close(0))
    step('four in a row', lambda d: [d.open(n) for n in range(4, 8)])
    step('three close at once', lambda d: [d.close(1) for _ in range(3)])
    step('opened and closed at once', lambda d: (d.open(8, wait=False), time.sleep(0.25), d.close(-1)))
    step('the workspace left', key('alt+2'))
    step('and back', key('alt+1'))
    step('floating', lambda d: d.open(9, '-i', '-g', '50x12+300+200'))
    step('the other focused', key('alt+j'))
    step('all closed', lambda d: [d.close(0) for _ in range(len(d.ps))])
finally:
    for d in ds:
        for p in d.ps:
            try:
                os.killpg(p.pid, signal.SIGTERM)
            except OSError:
                pass
    for w in 'cn':
        pair.no_desktop(nest + w)
print('windows: ' + (f'{bad} steps differ' if bad else 'the same'))
sys.exit(bad > 0)
