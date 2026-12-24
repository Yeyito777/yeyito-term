"""What migrate.py and saves.py share: text of every kind, and a look at all of
it that a terminal still has."""
import base64, random, subprocess, time

import pair

MARKS = 12


def text(n, seed, cols, images=False):
    """n lines of everything: short, long, wrapped, coloured, wide, with colour up to the edge. MARKS of them hold a mark, and
    with images one that hangs on that line and the next two."""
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
        at = (2 * m + 1) * n // (2 * MARKS)
        out[at] = f'\x1b[33mmark{m:02}x\x1b[m of {MARKS}'
        if images:
            pixels = base64.b64encode(bytes(v for y in range(24) for x in range(24) for v in (x * 10, y * 10, m * 20))).decode()
            out[at] += f' \x1b_Ga=T,f=24,s=24,v=24,c=8,r=3,C=1,q=2,i={m + 1};{pixels}\x1b\\'
            out[at + 1] = out[at + 2] = f'under image {m}'[:12]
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


def differ(kind, a, b, D):
    """How look() b is not what a was: how much is wrong, and lines that say it."""
    wrong, say = 0, []
    for what in a:
        if what == 'all text':
            ok = a[what] == b[what] and len(a[what]) > 100000
            say.append(f'  all text: {len(a[what])} bytes before, {len(b[what])} after, {"the same" if a[what] == b[what] else "NOT THE SAME"}')
            if not ok:
                for w, x in (('before', a), ('after', b)):
                    open(f'{D}/out-kept-{w}.txt', 'wb').write(x[what])
        else:
            off = pair.off(a[what], b[what])
            ok = not (off > pair.TOL).any()
            if not ok:
                pair.picture(a[what], b[what], off, f'{D}/out-kept-{kind}-{what}.png'.replace(' ', '-'))
                say.append(f'  {what}: {int((off > pair.TOL).sum())} pixels differ, first {pair.where(off)[0]}')
        wrong += not ok
    say.append(f'  {sum(w != "all text" for w in a)} pictures compared')
    return wrong, say
