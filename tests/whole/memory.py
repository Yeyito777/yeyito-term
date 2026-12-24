"""What a terminal's memory comes to with a full history, beside the C st.
    memory.py DIR [COLUMNS...]          (default 120 225)
Each case is a terminal of its own; after its last line it is also cleared
and made narrow. CBANG names another cbang, TERM_DIR another program than
DIR/term, C another st, WHICH only one of the two (c, n)."""
import os, random, shutil, signal, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor

import pair

D = os.path.abspath(sys.argv[1])
widths = [int(x) for x in sys.argv[2:]] or [120, 225]
signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
LINES = 36000       # the history holds 32768
name = 'memory%d' % os.getpid()
prog = f'{D}/run-{name}'


def lines(kind, cols):
    r = random.Random(3)
    if kind == 'numbers':
        return b''.join(b'%d\r\n' % i for i in range(LINES))
    if kind == 'source':        # what is ordinary: the C st's own source
        files = [os.path.join(p, f) for p, _, fs in sorted(os.walk(D + '/csrc')) if '/.git' not in p for f in sorted(fs) if f.endswith(('.c', '.h', '.m'))]
        out = b''.join(open(f, 'rb').read() for f in files).split(b'\n')
        return b'\r\n'.join((out * (LINES // len(out) + 1))[:LINES]) + b'\r\n'
    if kind == 'full':
        return b''.join((b'%7d ' % i + b'words and more ' * 40)[:cols - 1] + b'\r\n' for i in range(LINES))
    row = [''.join(f'\x1b[38;5;{r.randrange(256)}m{r.choice("abcdefgh")}' for _ in range(cols - 1)) + '\x1b[44m\x1b[K\x1b[m\r\n' for _ in range(50)]
    return ''.join(row[i % 50] for i in range(LINES)).encode()


def memory(t):
    """MB that are its own share, what is swapped out as well"""
    return sum(int(l.split()[1]) for l in open(f'/proc/{t.p.pid}/smaps_rollup') if l.startswith(('Pss:', 'SwapPss:'))) / 1024


def large(t):
    """MB the kernel gave in pages of 2 MB: it does when it has them, and then a little use costs a lot"""
    return sum(int(l.split()[1]) for l in open(f'/proc/{t.p.pid}/smaps_rollup') if l.startswith('AnonHugePages:')) / 1024


def case(w, cols, kind, desk):
    t = pair.Term(w, pair.ours(prog) + ['-i'] if w == 'n' else [os.environ.get('C', D + '/st'), '-i'], desk, (cols * pair.CW + 2 * pair.BORDER, 804), f'{D}/home{w}', ['play'])
    try:
        t.start()
        time.sleep(1)
        out = [memory(t)]
        t.ask(lines(kind, cols), 60)
        time.sleep(1)
        out += [memory(t), large(t)]
        t.size = (60 * pair.CW + 2 * pair.BORDER, 804)
        t.place()
        t.ask(b'')
        time.sleep(1)
        out.append(memory(t))
        t.ask(b'\x1b[3J\x1b[2J')
        time.sleep(1)
        out.append(memory(t))
        return out
    finally:
        t.stop()


def lane(job):
    w, cols, kinds = job
    if w == 'n' and not os.path.exists(prog):
        raise SystemExit('no program')
    time.sleep(jobs.index(job) * 3)     # desktops that start together take each other's display
    desk = pair.desktop(f'{name}{w}{cols}')
    try:
        return [(kind, w, cols, case(w, cols, kind, desk)) for kind in kinds]
    finally:
        pair.no_desktop(f'{name}{w}{cols}')


KINDS = ['numbers', 'source', 'full', 'colours']
jobs = [(w, c, KINDS) for c in widths for w in os.environ.get('WHICH', 'cn')]
shutil.copytree(os.environ.get('TERM_DIR', D + '/term'), prog, ignore=shutil.ignore_patterns('*.save', 'copy-*', '*.log'))
try:
    with ThreadPoolExecutor(4) as pool:
        got = [x for l in pool.map(lane, jobs) for x in l]
finally:
    subprocess.run([pair.CBANG, 'quit', prog], capture_output=True)
    shutil.rmtree(prog, ignore_errors=True)
print(f'{"MB":24}{"at the start":>14}{"history full":>14}{"in large pages":>16}{"60 columns":>14}{"cleared":>14}')
for kind, w, cols, m in sorted(got, key=lambda x: (x[2], KINDS.index(x[0]), x[1])):
    print(f'{cols:4} {kind:12}{"C" if w == "c" else "C!":7}' + ''.join(f'{x:{16 if i == 2 else 14}.0f}' for i, x in enumerate(m)))
