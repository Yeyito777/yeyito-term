"""How fast the C st and this one are, side by side, for a quiet machine:
big outputs, key to screen, start, processor time while idle, memory.
    speed.py DIR [ROUNDS]
The two take turns. Both draw with the processor in a nested desktop, so the
drawing is slower there than on the graphics card, for both. CBANG names
another cbang; C another st (default DIR/st, as it is)."""
import os, random, shutil, signal, socket, statistics, subprocess, sys, tempfile, time

from Xlib import X, XK
from Xlib.ext import xtest

import pair

here = os.path.dirname(os.path.abspath(__file__))
D, rounds = os.path.abspath(sys.argv[1]), int((sys.argv + ['3'])[2])
signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
START = {'c': [os.environ.get('C', D + '/st')], 'n': pair.ours(D + '/term')}
NAME = {'c': 'C', 'n': 'C!'}
SIZE = (964, 804)
MB = 1 << 20
nest = 'speed%d' % os.getpid()
tmp = tempfile.mkdtemp(prefix='st-speed-')


def outputs():
    """What is written: name -> file."""
    r = random.Random(1)
    source = b''.join(open(os.path.join(p, f), 'rb').read() for p, _, fs in sorted(os.walk(D + '/csrc')) if '/.git' not in p for f in sorted(fs) if f.endswith(('.c', '.h', '.m')))
    lines = source.replace(b'\n', b'\r\n')
    colour = ''.join(f'\x1b[38;2;{r.randrange(256)};{r.randrange(256)};{r.randrange(256)}m\x1b[48;5;{r.randrange(256)}m{chr(r.randrange(33, 127))}' for _ in range(40000))
    screens = ''.join('\x1b[H' + ''.join(f'\x1b[{y + 1};1H\x1b[{r.randrange(30, 38)};{r.choice("134")}m' + ''.join(r.choice('abcdefgh ') for _ in range(118)) for y in range(39)) for _ in range(60))
    wide = ''.join(''.join(r.choice('日本語テスト漢字éüñ─│┌┐') for _ in range(50)) + '\r\n' for _ in range(4000))
    texts = {'cat of source, 40 MB': (lines * (40 * MB // len(lines) + 1))[:40 * MB], 'seq 3000000': b''.join(b'%d\r\n' % i for i in range(1, 3000001)),
             'a colour for each character, 20 MB': (colour * (20 * MB // len(colour) + 1)).encode(), 'whole screens anew, 20 MB': (screens * (20 * MB // len(screens) + 1)).encode(),
             'Japanese, accents, boxes, 20 MB': (wide * (20 * MB // len(wide.encode()) + 1)).encode()}
    out = {}
    for i, (k, b) in enumerate(texts.items()):
        out[k] = f'{tmp}/{i}'
        with open(out[k], 'wb') as f:
            f.write(b)
    return out


def tree(pid):
    """The terminal's own processes, without the program in it (which has another session)."""
    out = []
    for p in filter(str.isdigit, os.listdir('/proc')):
        try:
            if int(open(f'/proc/{p}/stat').read().rsplit(')', 1)[1].split()[3]) == pid:
                out.append(int(p))
        except OSError:
            pass
    return out


def cpu(ps):
    """ms of processor time so far, to the nanosecond where the kernel says it"""
    ns = 0
    for p in ps:
        for t in os.listdir(f'/proc/{p}/task'):
            ns += int(open(f'/proc/{p}/task/{t}/schedstat').read().split()[0])
    return ns / 1e6


def memory(ps):
    """MB that are its own share"""
    kb = 0
    for p in ps:
        for l in open(f'/proc/{p}/smaps_rollup'):
            if l.startswith('Pss:'):
                kb += int(l.split()[1])
    return kb / 1024


def once(w, files, add):
    s = tempfile.mktemp(dir=tmp)
    door = socket.socket(socket.AF_UNIX)
    door.bind(s)
    door.listen(1)
    door.settimeout(60)
    t = pair.Term(w, START[w], desks[w], SIZE, f'{D}/home{w}', None)
    shown = subprocess.Popen(['true'])      # (the first start of a program from Python is slower)
    shown.wait()
    t0 = time.perf_counter()
    t.p = subprocess.Popen(t.command + ['-i', '-g', '120x40', '-e', 'python3', here + '/speed_child.py', s], stdout=t.log, stderr=t.log, stdin=subprocess.DEVNULL, start_new_session=True, env=t.env)
    try:
        while not (new := t.windows()):
            if time.perf_counter() - t0 > 60:
                raise SystemExit(f'{w}: no window')
            time.sleep(0.002)
        add('start: the window is there, ms', (time.perf_counter() - t0) * 1000)
        t.win = new[-1]
        t.w = t.d.create_resource_object('window', t.win)
        inner = door.accept()[0]
        add('start: the program in it runs, ms', (time.perf_counter() - t0) * 1000)
        t.place()
        time.sleep(1.5)
        ps = tree(t.p.pid)
        add('memory after the start, MB', memory(ps))
        f = inner.makefile()
        for k, name in files.items():
            before = cpu(ps)
            inner.sendall((name + '\n').encode())
            add(k + ', s', float(f.readline()))
            add(k + ', processor s', (cpu(ps) - before) / 1000)
        add('memory after that, history full, MB', memory(ps))
        inner.shutdown(socket.SHUT_WR)
        time.sleep(1.5)
        keys(t, ps, add)
        t.x('mousemove', 1900, 1050)
        time.sleep(1)
        before = cpu(ps)
        time.sleep(5)
        add('idle: processor ms in a second', (cpu(ps) - before) / 5)
    finally:
        t.stop()
        door.close()


def keys(t, ps, add):
    """From a key's press to its letter in the window."""
    t.x('windowfocus', t.win)
    d = t.d
    code = {c: d.keysym_to_keycode(XK.string_to_keysym(c)) for c in 'xm'}
    o = t.w.translate_coords(t.root, 0, 0)
    before = cpu(ps)
    for i in range(80):
        x = pair.BORDER + i * pair.CW
        cell = lambda: t.root.get_image(-o.x + x, -o.y + pair.BORDER, pair.CW, pair.CH, X.ZPixmap, 0xffffffff).data
        time.sleep(0.03 + random.random() * 0.02)
        was = cell()
        c = code['xm'[i % 2]]
        xtest.fake_input(d, X.KeyPress, c)
        d.sync()
        t0 = time.perf_counter()
        while cell() == was:
            if time.perf_counter() - t0 > 2:
                break
        add('key to screen, ms', (time.perf_counter() - t0) * 1000)
        xtest.fake_input(d, X.KeyRelease, c)
        d.sync()
    add('processor ms for a key', (cpu(ps) - before) / 80)


got, desks = {}, {}
try:
    for w in 'cn':
        desks[w] = pair.desktop(nest + w)
    files = outputs()
    print('load at the start', os.getloadavg()[0], flush=True)
    for r in range(rounds):
        for w in ('cn', 'nc')[r % 2]:
            once(w, files, lambda k, v: got.setdefault(k, {'c': [], 'n': []})[w].append(v))
finally:
    for w in 'cn':
        pair.no_desktop(nest + w)
    shutil.rmtree(tmp, ignore_errors=True)
print('load at the end', os.getloadavg()[0])
print(f'{"the middle of all (least - most)":46}{"C":>26}{"C!":>26}    C! / C')
for k, v in got.items():
    m = {w: statistics.median(v[w]) for w in 'cn'}
    f = lambda w: f'{m[w]:9.2f} ({min(v[w]):.2f} - {max(v[w]):.2f})'
    print(f'{k:46}{f("c"):>26}{f("n"):>26}    {m["n"] / m["c"] if m["c"] else 0:6.2f}')
