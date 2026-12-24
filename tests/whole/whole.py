"""The whole program against the C st: the same sessions in both, compared
pixel by pixel after each step.
    whole.py DIR play|live|record [NAME...]
play: recordings (rec/) and tables, the same bytes to both. live: the same keys
and mouse to a real program in each. record: a session in the C, into rec/."""
import json, lzma, os, re, shlex, shutil, signal, subprocess, sys, threading, time

import pair, tables
from sessions import SESSIONS

here = os.path.dirname(os.path.abspath(__file__))
D, what, names = os.path.abspath(sys.argv[1]), sys.argv[2], sys.argv[3:]
OUT = os.environ.get('OUT', D + '/out')   # pictures of what differs
VBT = os.path.expanduser('~/Workspace/active-development/vimbrowser-tui/build')
SIZE = (964, 804)               # 120 x 40
TERM = f'{D}/run{os.getpid()}'        # a copy of its own, so that cbang's questions are about this one
START = {'c': [D + '/stref', '-i'],
         'n': pair.ours(TERM) + ['-i']}
if os.environ.get('CONTROL'):         # the C against itself: what differs then is the programs' doing
    START['n'] = START['c']
FEW = int(os.environ.get('FEW', 4))     # this many pixels may differ: slanted letters reach into the next cell, and the C may wipe that


def both(f, *a):
    """f with each terminal, at the same time."""
    out, ts = {}, []
    for t in terms:
        def one(t=t):
            out[t.which] = f(t, *a)
        ts.append(threading.Thread(target=one))
        ts[-1].start()
    for t in ts:
        t.join()
    if len(out) < len(terms):
        raise SystemExit('a terminal is gone')
    return [out[t.which] for t in terms]


def home(w):
    return f'{TERM}-home{w}'


def fresh():
    """Homes as they were made: programs remember things in them (nvim the last place in each file)."""
    for w in 'cn':
        shutil.rmtree(home(w), ignore_errors=True)
        shutil.copytree(f'{D}/home{w}', home(w), symlinks=True, ignore=shutil.ignore_patterns('.state', 'state', '.runtime', '.zshhistory'))


def opened(which, child, size=SIZE):
    env = {'ZDOTDIR': '', 'XDG_STATE_HOME': f'{home(which)}/.state', 'XDG_CACHE_HOME': f'{home(which)}/.cache', 'GIT_CONFIG_GLOBAL': f'{home(which)}/.gitconfig',
           'PAGER': 'less', 'LESS': '', 'PATH': f'{D}/bin:' + os.environ['PATH']}
    env.pop('ZDOTDIR')
    t = pair.Term(which, START[which], desks[which], size, f'{home(which)}', child, env)
    t.start()
    return t


def step(t, s):
    kind, _, rest = s.partition(' ')
    a = rest.split()
    if kind == 'k':
        t.x('key', '--delay', 25, *a)
    elif kind == 't':
        t.x('type', '--delay', 25 if rest.isascii() else 100, rest)
    elif kind == 'm':
        t.x('mousemove', '--window', t.win, *a)
    elif kind == 'c':
        t.x('mousemove', '--window', t.win, *a[1:], 'click', a[0])
    elif kind == 'd':
        # With pauses: nvim selects nothing when a whole drag comes to it in one piece.
        t.x('mousemove', '--window', t.win, a[0], a[1], 'mousedown', 1)
        time.sleep(0.04 * pair.SLOW)
        t.x('mousemove', '--window', t.win, (int(a[0]) + int(a[2])) // 2, a[3])
        time.sleep(0.04 * pair.SLOW)
        t.x('mousemove', '--window', t.win, a[2], a[3])
        time.sleep(0.04 * pair.SLOW)
        t.x('mouseup', 1)
    elif kind == 's':
        t.size = (int(a[0]), int(a[1]))
        t.place()
    elif kind == 'p':
        time.sleep(float(a[0]))
    else:
        raise SystemExit(f'what is this step: {s}')


bad = left = 0


def compare(name, i, s):
    global bad, left
    time.sleep(0.06)
    for t in terms:
        g = t.w.get_geometry()
        if (g.width, g.height) != tuple(t.size):
            print(f'{name} {i}: the window of {t.which} had become {g.width}x{g.height}, put right')
            t.place()
    r = pair.same(*terms, few=FEW)
    if not r:
        return True
    a, b, d = r
    # The C paints only the rows that changed, and bits of letters stay in
    # others: painted whole it has to be like the new one, which must not change.
    before = pair.last[1]
    for t in terms:
        t.uncover()
    time.sleep(0.3)
    again = pair.same(*terms, few=FEW, most=2.5)
    still = any((pair.off(p, q) > pair.TOL).sum() <= FEW for p in before for q in pair.last[1])
    if not again and still:
        left += 1
        pair.picture(a, b, d, f'{OUT}/left-{name}-{i:02}.png')
        return True
    bad += 1
    if again:
        a, b, d = again
    elif not still:
        print(f'{name} {i}: the new one changed when painted again')
    path = f'{OUT}/{name}-{i:02}.png'
    pair.picture(a, b, d, path)
    w = pair.where(d)
    if (d > pair.TOL).mean() > 0.5:         # nearly all of it: is the window not drawn at all?
        print(f'{name} {i}: the new one has not drawn its window; it is', terms[1].w.get_geometry(), terms[1].w.get_attributes().map_state)
        n = terms[1]
        n.log.seek(0)
        print(n.log.read()[-1500:])
        subprocess.run([pair.CBANG, 'shot', TERM, f'{OUT}/black.ppm'], capture_output=True)
        for q in ('status', 'errors', 'gpu', 'perf', 'pty', 'dump win term.col term.row'):
            print(subprocess.run([pair.CBANG, q.split()[0], TERM, *q.split()[1:]], capture_output=True, text=True).stdout[-1500:])
    print(f'{name} {i} ({s}): {int((d > pair.TOL).sum())} pixels differ, by up to {int(d.max())}: ' + '; '.join(w[:4]) + (f'; {len(w) - 4} more rows' if len(w) > 4 else '') + f'  {path}', flush=True)
    return False


def known(t):
    """The first time ever a style needs another font, this one asks for its fonts beside the drawing: waits until it knows them all."""
    t.ask(''.join(f'\x1b[{s}m\u65e5\U0001f44d\x1b[m' for s in ('0', '1', '3', '1;3')).encode())
    last, since, end = None, time.time(), time.time() + 20
    while time.time() - since < 1 * pair.SLOW and time.time() < end:
        p = t.shot()
        if last is None or (p != last).any():
            last, since = p, time.time()
        time.sleep(0.05)
    t.ask(b'\x1bc')


def play(name, steps, size):
    """steps: (what it is, bytes)"""
    global terms, bad
    terms = [opened(w, ['play'], size) for w in 'cn']
    try:
        ok = 0
        cells = b'\x1b[%d;%dR' % ((size[1] - 2 * pair.BORDER) // pair.CH, (size[0] - 2 * pair.BORDER) // pair.CW)
        for t in terms:         # it has to have heard of its window's size
            end = time.time() + 10 * pair.SLOW
            while (got := t.ask(b'\x1b[999;999H\x1b[6n\x1b[H')) != cells:
                if time.time() > end:
                    raise SystemExit(f'{name}: the window of {t.which} has its size, but its screen is {got!r}, not {cells!r}')
                time.sleep(0.1)
        if name.startswith(('letters', 'emoji', 'random', 'boxes', 'colours')):
            both(known)         # (both: fonts that were needed before are looked at first)
        for i, (s, d) in enumerate(steps):
            a, b = both(lambda t: t.ask(d))
            if a != b:
                bad += 1
                print(f'{name} {i} ({s}): answers differ: C {a[:200]!r}, new {b[:200]!r}')
            ok += compare(name, i, s)
        print(f'{name}: {ok} of {len(steps)} pictures the same', flush=True)
    finally:
        for t in terms:
            t.stop()


def command(run):
    return ['sh', '-c', f'cd "{D}/demo"; {run.replace("VTTEST", D + "/vttest").replace("BROWSER", f"VBT_HOME={D}/browser {VBT}/vimbrowser-tui {here}/page.html")}']


def live(name):
    global terms
    fresh()
    s = SESSIONS[name]
    terms = []
    for w in 'cn':
        t = pair.Term(w, START[w], desks[w], SIZE, f'{home(w)}', None, dict(XDG_STATE_HOME=f'{home(w)}/.state', XDG_CACHE_HOME=f'{home(w)}/.cache',
                      GIT_CONFIG_GLOBAL=f'{home(w)}/.gitconfig', PAGER='less', LESS='', PATH=f'{D}/bin:' + os.environ['PATH']))
        go = f'{t.dir}/go'
        c = command(s['run'])
        c[2] = f'touch {go}.ready; until [ -e {go} ]; do sleep 0.05; done; ' + c[2] + '; sleep 100'       # it starts at the right size
        if os.environ.get('HEARD'):         # what the program was sent, into a file there
            c = ['script', '-qe', '-I', f'{OUT}/heard-{name}-{w}', '-c', shlex.join(c)]
        t.start(c, go + '.ready')
        open(go, 'w')
        terms.append(t)
    try:
        ok = 0
        for i, st in enumerate(s['steps']):
            both(step, st)
            ok += compare('live-' + name, i, st)
        print(f'{name}, live: {ok} of {len(s["steps"])} pictures the same', flush=True)
    finally:
        for t in terms:
            t.stop()


def record(name):
    global terms
    fresh()
    s = SESSIONS[name]
    c = command(s['run'])
    c[2] = 'sleep 1; ' + c[2]
    t = opened('c', ['run'] + c)
    terms = [t]
    steps = []
    try:
        for st in s['steps']:
            step(t, st)
            got = t.read(1.2 if st[0] == 'p' else 0.35, 3)
            if got:
                steps.append((st, got))
    finally:
        t.stop()
    save(name, SIZE, steps)


def reduce(name, step):
    """The fewest bytes that still show a difference, from a table's or recording's first steps."""
    global terms
    steps = tables.fuzz(int(name[6:]))[0] if name.startswith('random') else (tables.TABLES[name]() if name in tables.TABLES else load(name))[0]
    text = b''.join(d for _, d in steps[:step + 1])
    parts = re.findall(rb'\x1b[P_\]][^\x07\x1b]*(?:\x07|\x1b\\)|\x1b\[[0-9;:?<>=!]*[ $]?[@-~]|\x1b[#()].|\x1b.|[\xc0-\xff][\x80-\xbf]+|.', text, re.S)
    terms = [opened(w, ['play'], SIZE) for w in 'cn']

    def bad(ps):
        both(lambda t: t.ask(b'\x1bc\x1b[3J\x1b[H' + b''.join(ps) + b'\x1b[?2026l'))
        time.sleep(0.05)
        if not pair.same(*terms, few=FEW, most=0.3):
            return False
        for t in terms:
            t.uncover()
        return pair.same(*terms, few=FEW, most=0.6) is not None
    try:
        if not bad(parts):
            print('no difference after a repaint')
            return
        n = 2
        while len(parts) > 1 and n <= len(parts):
            size = max(1, len(parts) // n)
            for i in range(0, len(parts), size):
                less = parts[:i] + parts[i + size:]
                if less and bad(less):
                    parts, n = less, max(2, n - 1)
                    break
            else:
                if size == 1:
                    break
                n = min(len(parts), n * 2)
        bad(parts)
        a, b = (t.shot() for t in terms)
        pair.picture(a, b, pair.off(a, b), f'{OUT}/reduced-{name}-{step:02}.png')
        print(f'{name} {step}: {b"".join(parts)!r}', '; '.join(pair.where(pair.off(a, b))))
    finally:
        for t in terms:
            t.stop()


def save(name, size, steps):
    steps = [(s, re.sub(rb'[\w.]{3,}@gmail\.com', lambda m: b'x' * (len(m[0]) - 12) + b'@example.com', b)) for s, b in steps]      # nobody's address (as long as it was)
    text = json.dumps({'size': size, 'steps': [(s, b.decode('latin-1')) for s, b in steps]})
    os.makedirs(here + '/rec', exist_ok=True)
    with open(f'{here}/rec/{name}.xz', 'wb') as f:
        f.write(lzma.compress(text.encode()))
    print(f'{name}: {len(steps)} steps, {sum(len(b) for _, b in steps)} bytes')


def load(name):
    if name == 'exocortex':         # scroll's recording of its interface, with a made-up conversation
        got = [json.loads(x)['s'].encode('latin-1') for x in open(here + '/../scroll/real/exocortex.rec')]
        return [(f'{i}', b''.join(got[i:i + 4])) for i in range(0, len(got), 4)], (120 * pair.CW + 4, 30 * pair.CH + 4)
    r = json.loads(lzma.open(f'{here}/rec/{name}.xz').read())
    return [(s, b.encode('latin-1')) for s, b in r['steps']], tuple(r['size'])


os.makedirs(OUT, exist_ok=True)
signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))         # the desktops are stopped all the same
shutil.copytree(D + '/term', TERM)
fresh()
desks = {}
nest = 'whole%d' % os.getpid()
try:
    for w in ('c' if what == 'record' else 'cn'):
        desks[w] = pair.desktop(nest + w)
    recs = sorted(f[:-3] for f in os.listdir(here + '/rec') if f.endswith('.xz')) if os.path.isdir(here + '/rec') else []
    if what == 'record':
        for n in names or [n for n in SESSIONS]:
            record(n)
    elif what == 'reduce':
        reduce(names[0], int(names[1]))
    elif what == 'live':
        for n in names or [n for n, s in SESSIONS.items() if s.get('live')]:
            live(n)
    else:
        for n in names or list(tables.TABLES) + ['exocortex'] + recs:
            if n.startswith('/'):       # a file: its bytes, a picture after each line that is only ---
                play(os.path.basename(n), [(str(k), b) for k, b in enumerate(open(n, 'rb').read().split(b'\n---\n'))], SIZE)
            elif n.startswith('random'):
                play(n, *tables.fuzz(int(n[6:])))
            elif n in tables.TABLES:
                play(n, *tables.TABLES[n]())
            else:
                play(n, *load(n))
finally:
    for w in 'cn':
        pair.no_desktop(nest + w)
    for d in (TERM, home('c'), home('n')):
        shutil.rmtree(d, ignore_errors=True)
print(f'{left} pictures with bits the C leaves behind until it paints everything (out/left-*)')
print('the whole: ' + ('%d differences' % bad if bad else 'the same'))
sys.exit(bad > 0)
