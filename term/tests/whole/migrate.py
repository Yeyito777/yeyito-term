"""New code with another layout, applied to open terminals: is all their text
still there?
    migrate.py DIR OLD NEW [COLUMNS]
OLD and NEW are program folders (each with its changeable/; NEW's may hold a
migrate.cbang). Three terminals run OLD: one with a full history, one with a
full-screen program over its history, one that is scrolled back. What they show
at places all over the history, and all their text through the clipboard, is
taken before `cbang apply` and after it. CBANG names another cbang."""
import os, random, shutil, signal, subprocess, sys, tempfile, time
from concurrent.futures import ThreadPoolExecutor

import pair

D, OLD, NEW = map(os.path.abspath, sys.argv[1:4])
cols = int((sys.argv + ['120'])[4])
signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
name = 'migrate%d' % os.getpid()
prog = f'{D}/run-{name}'
SIZE = (cols * pair.CW + 2 * pair.BORDER, 804)
MARKS = 12


def text(n, seed):
    """n lines of everything: short, long, wrapped, coloured, wide, with colour up to the edge. MARKS of them hold a mark."""
    r = random.Random(seed)
    words = [''.join(r.choice('abcdefghijklmnopqrstuvwxyz') for _ in range(r.randrange(2, 10))) for _ in range(500)]
    out = []
    for i in range(n):
        k = r.random()
        s = ' '.join(r.choice(words) for _ in range(r.randrange(1, 12)))
        if k < 0.15:
            s = ''
        elif k < 0.3:
            s = '  ' * r.randrange(1, 20) + s + ' ' * r.randrange(9)
        elif k < 0.45:
            s = ''.join(f'\x1b[{r.choice([1, 3, 4, 7, 9])};38;5;{r.randrange(256)}m{r.choice(words)}\x1b[m ' for _ in range(r.randrange(1, 15)))
        elif k < 0.5:
            s = f'\x1b[48;2;{r.randrange(90)};{r.randrange(90)};{r.randrange(90)}m{s}\x1b[K\x1b[m'
        elif k < 0.55:
            s = ''.join(r.choice('日本語テスト漢字éüñ─│┌┐') for _ in range(r.randrange(1, cols)))
        elif k < 0.6:
            s = ' '.join(r.choice(words) for _ in range(r.randrange(20, 80)))
        elif k < 0.63:
            s = s + f'\x1b[{cols - 3}G\x1b[42mend\x1b[m'
        out.append(f'{i} {s}')
    for m in range(MARKS):
        out[(2 * m + 1) * n // (2 * MARKS)] = f'\x1b[33mmark{m:02}x\x1b[m of {MARKS}'
    return '\r\n'.join(out).encode()


def memory(t):
    return sum(int(l.split()[1]) for l in open(f'/proc/{t.p.pid}/smaps_rollup') if l.startswith(('Pss:', 'SwapPss:'))) / 1024


def still(t, most=6):
    """A picture that stays: smooth scrolling is over."""
    p, end, good = t.shot(), time.time() + most * pair.SLOW, 0
    while time.time() < end and good < 3:
        time.sleep(0.12)
        q = t.shot()
        good = good + 1 if (p == q).all() else 0
        p = q
    return p


def look(t, places=True):
    """What it shows now, at the marks, and all its text."""
    t.x('windowfocus', t.win)
    got = {'as it was': still(t)}
    if not places:
        return got
    t.x('key', '--delay', '30', 'shift+Escape')
    for m in range(MARKS):
        t.x('type', '--delay', '15', f'?mark{m:02}x')
        t.x('key', 'Return')
        got[f'mark {m}'] = still(t)
    t.x('key', '--delay', '40', 'g', 'g')
    got['the top'] = still(t)
    subprocess.run(['/usr/bin/xclip', '-selection', 'clipboard'], input=b'nothing yet', env=t.env)
    t.x('key', '--delay', '60', 'shift+v', 'shift+g', 'y')
    end = time.time() + 15 * pair.SLOW
    while time.time() < end:
        c = subprocess.run(['timeout', '10', '/usr/bin/xclip', '-o', '-selection', 'clipboard'], capture_output=True, env=t.env).stdout
        if c != b'nothing yet':
            break
        time.sleep(0.2)
    got['all text'] = c
    t.x('key', '--delay', '40', 'Escape', 'Escape', 'shift+Escape')
    t.x('type', '--delay', '15', ':noh')
    t.x('key', 'Return', 'i')
    got['at the end again'] = still(t)
    return got


KINDS = ['full history', 'full-screen program', 'scrolled back']


def begin(kind):
    i = KINDS.index(kind)
    time.sleep(3 * i)           # desktops that start together take each other's display
    t = terms[kind] = pair.Term('n', pair.ours(prog) + ['-i'], pair.desktop(f'{name}{i}'), SIZE, f'{D}/homen', ['play'])
    t.start()
    t.ask(text(40000 if i == 0 else 3000, i), 60)
    if i == 1:
        t.ask(b'\x1b[?1049h\x1b[2J\x1b[5;5Hover it all')
    if i == 2:
        for _ in range(20):
            t.x('key', 'shift+Prior')
    return look(t, i == 0), memory(t)       # (asking it something would scroll it back down)


def after(kind):
    """What is wrong with it now, and what else there is to say."""
    t, (a, mb), wrong = terms[kind], before[kind], 0
    say = [f'{kind}: {mb:.0f} MB before, {memory(t):.0f} after']
    b = look(t, kind == KINDS[0])
    if kind == KINDS[1]:        # and what is under it
        t.ask(b'\x1b[?1049l')
        lines = look(t)['all text'].count(b'\n')
        say.append(f'  under it: {lines} lines of text, 3000 were written')
        wrong += lines < 3000
    for what in a:
        if what == 'all text':
            ok = a[what] == b[what] and len(a[what]) > 100000
            say.append(f'  all text: {len(a[what])} bytes before, {len(b[what])} after, {"the same" if a[what] == b[what] else "NOT THE SAME"}')
            if not ok:
                for w, x in (('before', a), ('after', b)):
                    open(f'{D}/out-migrate-{w}.txt', 'wb').write(x[what])
        else:
            off = pair.off(a[what], b[what])
            ok = not (off > pair.TOL).any()
            if not ok:
                pair.picture(a[what], b[what], off, f'{D}/out-migrate-{kind}-{what}.png'.replace(' ', '-'))
                say.append(f'  {what}: {int((off > pair.TOL).sum())} pixels differ, first {pair.where(off)[0]}')
        wrong += not ok
    t.ask(b''.join(b'more %d\r\n' % i for i in range(40000)), 60)      # and it goes on
    t.size = (SIZE[0] - 20 * pair.CW, 604)
    t.place()
    if t.p.poll() is not None or t.ask(b'\x1b[6n').count(b'R') != 1:
        wrong += 1
        say.append('  it does not answer any more')
    return wrong, say


shutil.copytree(OLD, prog, ignore=shutil.ignore_patterns('*.save', 'copy-*', '*.log'))
terms, bad = {}, 0
pool = ThreadPoolExecutor(3)
try:
    before = dict(zip(KINDS, pool.map(begin, KINDS)))
    shutil.rmtree(prog + '/changeable')
    shutil.copytree(NEW + '/changeable', prog + '/changeable')
    with tempfile.TemporaryFile() as out:
        t0, longest = time.time(), 0
        p = subprocess.Popen([pair.CBANG, 'apply', prog, '--quick'], stdout=out, stderr=out)
        while p.poll() is None:         # how long it stands still
            t1 = time.time()
            terms[KINDS[0]].ask(b'')
            longest = max(longest, time.time() - t1)
            time.sleep(0.005)
        out.seek(0)
        print('\n'.join(out.read().decode().strip().split('\n')[-6:]).replace(prog, ''))
    print(f'apply: {time.time() - t0:.1f} s, returned {p.returncode}; the full history waited {longest * 1000:.0f} ms at most')
    bad += p.returncode != 0
    time.sleep(2)
    for wrong, say in pool.map(after, KINDS):
        bad += wrong
        print('\n'.join(say))
    s = subprocess.run([pair.CBANG, 'status', prog], capture_output=True, text=True).stdout
    if s.count('errors=') != s.count('errors=0 '):
        bad += 1
        print(s.replace(prog, ''))
finally:
    for t in terms.values():
        t.stop()
    for i in range(3):
        pair.no_desktop(f'{name}{i}')
    subprocess.run([pair.CBANG, 'quit', prog], capture_output=True)
    shutil.rmtree(prog, ignore_errors=True)
print(f'{bad} wrong' if bad else 'nothing lost')
sys.exit(bad != 0)
