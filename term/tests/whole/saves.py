"""A terminal that is closed and comes back from its save: is it as it was?
    saves.py DIR A B [COLUMNS]
A and B are program folders: it is saved by A and brought back by B, one with a
full history and one with little in it. What it shows at places all over the
history and all its text are compared. CBANG names another cbang."""
import glob, os, shutil, signal, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor

import pair
from kept import differ, look, text

D, A, B = map(os.path.abspath, sys.argv[1:4])
cols = int((sys.argv + ['120'])[4])
signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
name = 'saves%d' % os.getpid()
SIZE = (cols * pair.CW + 2 * pair.BORDER, 804)


def one(job):
    i, lines = job
    time.sleep(3 * i)           # desktops that start together take each other's display
    a, b = (f'{D}/run-{name}-{i}{x}' for x in 'ab')
    t = None
    try:
        for src, dst in ((A, a), (B, b)):
            shutil.copytree(src, dst, ignore=shutil.ignore_patterns('*.save', '*.h[0-9]*', 'copy-*', '*.log'))
        desk = pair.desktop(f'{name}{i}')
        t = pair.Term('n', pair.ours(a) + ['-i'], desk, SIZE, f'{D}/homen', ['play'])
        t.start(geometry=f'{cols}x40')
        t.ask(text(lines, i, cols) + b'\r\n', 60)        # (the cursor comes back at the left)
        for h in (704, 804):        # coming back is also a resize, which drops coloured blanks at a line's end, as in the C
            t.size = (SIZE[0], h)
            t.place()
        before = look(t)
        p, end = t.p, time.time() + 10 * pair.SLOW
        os.kill(p.pid, signal.SIGTERM)
        while p.poll() is None and time.time() < end:
            time.sleep(0.05)
        said = p.poll()
        t.stop()
        saves = glob.glob(a + '/data/*.save')
        if len(saves) != 1:
            return 1, [f'{lines} lines: {len(saves)} saves after it ended with {said}']
        parts = [f for f in os.listdir(a + '/data') if f.startswith('st-')]
        mb = sum(os.path.getsize(f'{a}/data/{f}') for f in parts) / 1e6
        os.makedirs(b + '/data', exist_ok=True)
        for f in parts:
            shutil.copy2(f'{a}/data/{f}', b + '/data')
        t = pair.Term('n', pair.ours(b) + ['-i', '--from-save', os.path.basename(saves[0])[:-5]], desk, SIZE, f'{D}/homen', ['play'])
        t0 = time.time()
        t.start(geometry=f'{cols}x40')
        t.ask(b'')
        wrong, say = differ(f'{lines} lines', before, look(t), D)
        return wrong, [f'{lines} lines: a save of {mb:.1f} MB'] + say
    finally:
        if t:
            t.stop()
        pair.no_desktop(f'{name}{i}')
        for x in (a, b):
            subprocess.run([pair.CBANG, 'quit', x], capture_output=True)
            shutil.rmtree(x, ignore_errors=True)


bad = 0
with ThreadPoolExecutor(2) as pool:
    for wrong, say in pool.map(one, enumerate((40000, 2500))):
        bad += wrong
        print('\n'.join(say))
print(f'{bad} wrong' if bad else 'as it was')
sys.exit(bad != 0)
