"""New code with another layout, applied to open terminals: is all their text
still there?
    migrate.py DIR OLD NEW [COLUMNS]
OLD and NEW are program folders (each with its changeable/; NEW's may hold a
migrate.cbang, or MIGRATION names one: migrations/ has those of changes long
made; packed_history.cbang is for an OLD up to 9b6cb43). Three terminals run OLD: one with a full history, one with a
full-screen program over its history, one that is scrolled back. What they show
at places all over the history, and all their text through the clipboard, is
taken before `cbang apply` and after it. Images hang on some of the lines. CBANG names another cbang."""
import os, shutil, signal, subprocess, sys, tempfile, time
from concurrent.futures import ThreadPoolExecutor

import pair
from kept import differ, look, memory, text

D, OLD, NEW = map(os.path.abspath, sys.argv[1:4])
cols = int((sys.argv + ['120'])[4])
signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
name = 'migrate%d' % os.getpid()
prog = f'{D}/run-{name}'
SIZE = (cols * pair.CW + 2 * pair.BORDER, 804)


KINDS = ['full history', 'full-screen program', 'scrolled back']


def begin(kind):
    i = KINDS.index(kind)
    time.sleep(3 * i)           # desktops that start together take each other's display
    t = terms[kind] = pair.Term('n', pair.ours(prog) + ['-i'], pair.desktop(f'{name}{i}'), SIZE, f'{D}/homen', ['play'])
    t.start()
    t.ask(text(40000 if i == 0 else 3000, i, cols, True), 60)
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
    n, lines = differ(kind, a, b, D)
    wrong += n
    say += lines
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
    if 'MIGRATION' in os.environ:
        shutil.copy(os.environ['MIGRATION'], prog + '/changeable/migrate.cbang')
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
