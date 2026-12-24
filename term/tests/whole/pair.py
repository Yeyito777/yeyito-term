"""Two terminals, the C st and this one, each in a nested desktop of its own,
and what they show compared pixel by pixel."""
import os, select, shutil, signal, socket, subprocess, sys, tempfile, time

import numpy as np
from PIL import Image
from Xlib import X, display as xdisplay

here = os.path.dirname(os.path.abspath(__file__))
TOL = 2         # levels of a colour: the C draws through software GL there, which rounds
CW, CH, BORDER = 8, 20, 2       # a cell and the border, at the usual size
CBANG = os.environ.get('CBANG', os.path.expanduser('~/Workspace/active-development/cbang/cbang'))
SLOW = float(os.environ.get('SLOW', 0)) or max(1.0, os.getloadavg()[0] / os.cpu_count() / 2)     # wait this many times longer: on a busy machine


def desktop(name):
    """A nested desktop of that name; its display."""
    for attempt in range(6):        # another one starting at the same time may take its display
        r = subprocess.run(['dwm', 'start', name], capture_output=True, text=True)
        if r.returncode == 0:
            d = subprocess.run(['dwm', '-e', name, 'display'], capture_output=True, text=True, check=True).stdout.strip()
            subprocess.run(['xset', '-display', d, 'r', 'off'])         # a key held by a slow machine is not two
            return d
        time.sleep(1 + attempt)
    raise SystemExit(f'no nested desktop: {r.stderr[-500:]}')


def no_desktop(name):
    subprocess.run(['dwm', 'stop', name], capture_output=True)


def ours(program):
    """How the new terminal in that folder is started: as term/install.sh has it, but with none waiting for the next start (--spare)."""
    return [CBANG, '--many', '--fps', '0', '--bare', '--hidden', '--allow', 'pty,clipboard,files', '--class', 'st-256color,st-256color', program, '--']


class Term:
    """One terminal: which is 'c' or 'n' (new)."""

    def __init__(self, which, command, dpy, size, home, child, env=None):
        self.which, self.size = which, size
        self.env = dict(os.environ, DISPLAY=dpy, HOME=home, LANG='en_US.UTF-8', **(env or {}))
        for k in ('LC_ALL', 'TMUX', 'NO_COLOR', 'CLAUDECODE', 'WINDOWID', 'VTE_VERSION', 'SSH_CONNECTION'):
            self.env.pop(k, None)
        self.dir = tempfile.mkdtemp(prefix='st-whole-')
        self.log = open(self.dir + '/log', 'w+')
        self.server = self.s = None
        if child:       # child.py's arguments: it calls back
            self.server = socket.socket(socket.AF_UNIX)
            self.server.bind(self.dir + '/s')
            self.server.listen(1)
            self.server.settimeout(60)
            inner = ['python3', here + '/child.py', self.dir + '/s'] + child
        else:
            inner = None
        self.inner = inner
        self.command = command
        self.d = xdisplay.Display(dpy)
        self.root = self.d.screen().root

    def start(self, inner=None, ready=None, geometry='40x10'):
        """ready: a file the inner command makes when it runs, where nothing calls back"""
        before = set(self.windows())
        self.p = subprocess.Popen(self.command + ['-g', geometry, '-e'] + (self.inner or inner), stdout=self.log, stderr=subprocess.STDOUT,
                                  stdin=subprocess.DEVNULL, start_new_session=True, env=self.env)
        end = time.time() + 60
        self.win = None
        while time.time() < end and self.p.poll() is None:
            new = [w for w in self.windows() if w not in before]
            if new:
                self.win = new[-1]
                break
            time.sleep(0.02)
        if not self.win:
            self.log.seek(0)
            raise SystemExit(f'{self.which}: no window came: {self.log.read()[-2000:]}')
        self.w = self.d.create_resource_object('window', self.win)
        if self.server:
            self.s = self.server.accept()[0]
        while ready and not os.path.exists(ready) and time.time() < end:
            time.sleep(0.02)
        self.place()

    def windows(self):
        r = subprocess.run(['xdotool', 'search', '--onlyvisible', '--class', '^st-256color$|^St$|^st$'], capture_output=True, text=True, env=self.env)
        return [int(x) for x in r.stdout.split()]

    def place(self):
        """The size asked for, and the pointer out of the way."""
        good = 0        # it has to stay: a terminal asks for the size it was started with when it is ready
        for _ in range(100):
            if not good:
                self.x('windowmove', self.win, 0, 30, 'windowsize', self.win, *self.size)
            time.sleep(0.1)
            g = self.w.get_geometry()
            good = good + 1 if (g.width, g.height) == tuple(self.size) else 0
            if good == 5:
                break
        else:
            raise SystemExit(f'{self.which}: the window is {g.width}x{g.height}, not {self.size}')
        self.x('windowraise', self.win, 'windowfocus', self.win, 'mousemove', 1900, 1060)

    def x(self, *a):
        return subprocess.run(['xdotool', *map(str, a)], capture_output=True, text=True, env=self.env).stdout.strip()

    def shot(self):
        t = self.w.translate_coords(self.root, 0, 0)
        w, h = self.size
        i = self.root.get_image(-t.x, -t.y, w, h, X.ZPixmap, 0xffffffff)
        return np.frombuffer(i.data, np.uint8).reshape(h, w, 4)[:, :, 2::-1].astype(np.int16)

    def uncover(self):
        """Makes the terminal paint all of its window again: a window over it comes and goes."""
        t = self.w.translate_coords(self.root, 0, 0)
        w = self.root.create_window(-t.x, -t.y, self.size[0], self.size[1], 0, self.d.screen().root_depth, X.InputOutput, X.CopyFromParent, override_redirect=1, background_pixel=0x808080)
        w.map()
        self.d.sync()
        time.sleep(0.05)
        w.destroy()
        self.d.sync()

    def send(self, d):
        self.s.sendall(d)

    def read(self, quiet=0.05, most=1.0):
        got, end = b'', time.time() + most
        while time.time() < end and select.select([self.s], [], [], quiet)[0]:
            d = self.s.recv(1 << 20)
            if not d:
                break
            got += d
        return got

    def ask(self, d, most=30):
        """Writes d and waits until the terminal has read all of it. What else it answered."""
        self.send(d + b'\x1b[5n')
        got, end = b'', time.time() + most * SLOW
        while b'\x1b[0n' not in got and time.time() < end:
            got += self.read(0.02, 0.5)
        if b'\x1b[0n' not in got:
            return got + b' (NO ANSWER)'
        return got.replace(b'\x1b[0n', b'', 1)

    def stop(self):
        try:
            os.killpg(self.p.pid, signal.SIGTERM)
            self.p.wait(5)
        except Exception:
            pass
        self.d.close()
        shutil.rmtree(self.dir, ignore_errors=True)


def off(a, b):
    """How far apart two pictures are, without the border, which the C does not always clean."""
    d = np.abs(a - b).max(2)
    e = BORDER + 1
    d[:e] = d[-e:] = 0
    d[:, :e] = d[:, -e:] = 0
    return d


last = [[], []]          # the last pictures same() saw of each


def same(c, n, few=0, most=4.0):
    """Waits until both show the same: the two may blink in turns, so any of the
    last pictures of the one may be like any of the other's. The nearest
    pictures and how they differ, None if they don't."""
    end = time.time() + most * SLOW
    seen = last[:] = [], []
    news = time.time()          # when one of them last showed something it had not before
    while True:
        for t, l in zip((c, n), seen):
            p = t.shot()
            if not any((p == q).all() for q in l):
                l.append(p)
                del l[:-3]
                news = time.time()
        for a in seen[0]:
            for b in seen[1]:
                if (off(a, b) > TOL).sum() <= few:
                    return None
        if time.time() > min(end, news + 1.5 + 0.7 * SLOW):
            ends = [(int((off(a, b) > TOL).sum()), i, j) for i, a in enumerate(seen[0]) for j, b in enumerate(seen[1])]
            _, i, j = min(ends)
            a, b = seen[0][i], seen[1][j]
            return a, b, off(a, b)
        time.sleep(0.05)


def where(d):
    """The cells that differ, as ranges for each row of the screen."""
    ys, xs = np.nonzero(d > TOL)
    rows = {}
    for y, x in zip((ys - BORDER) // CH, (xs - BORDER) // CW):
        rows.setdefault(int(y), set()).add(int(x))
    out = []
    for y, s in sorted(rows.items()):
        s = sorted(s)
        out.append(f'row {y}: columns {s[0]}-{s[-1]} ({len(s)} cells)')
    return out


def picture(a, b, d, path):
    """The C's, ours, and what differs, side by side."""
    h, w = d.shape
    o = np.zeros((h, w * 3 + 8, 3), np.uint8)
    o[:, :w], o[:, w + 4:2 * w + 4] = a, b
    o[:, 2 * w + 8:] = np.minimum(d * 4 + (d > TOL) * 60, 255)[:, :, None]
    Image.fromarray(o).save(path)
