# Scripts for ref.c and main.cbang: python3 generate.py SEED STEPS
import random, sys
r = random.Random(int(sys.argv[1])); steps = int(sys.argv[2])
out = []
def p(*a): out.append(' '.join(map(str, a)))
t = 0
def rect(rows, cols, top, bot):
    k = r.random()
    if k < .03: return r.choice(['', 'x,1,2,3', '3,3', '5,1,2,9', '1,,2,3', '1,2,3', ' 1, 2,8,9', '1,1,5,9,7', '1x,2,3,4', '99999999999,1,2,3', '-4,-4,99,99', '1,1,5,9x', '+2,+3,6,20'])
    T = r.choice([top, top, r.randrange(rows)]); B = r.choice([bot, bot, r.randrange(rows)])
    L = r.choice([0, 4, r.randrange(cols)]); R = r.choice([cols, cols, r.randrange(cols) + 1, L + 6])
    return f'{T+1},{L+1},{B+1},{R}'
def session():
    global t
    rows, cols = r.randrange(6, 40), r.randrange(8, 60)
    alt = r.random() < .75
    p('Z', rows, cols, int(alt), int(r.random() > .02), r.choice([100, 100, 100, 0, 37]), r.choice([0, 1, 2, 2]))
    t += 1000; p('T', t * 1000 // 1)
    us = t * 1000
    p('F')
    top = r.choice([0, 0, r.randrange(rows - 3)]); bot = r.choice([rows - 1, rows - 2, r.randrange(top + 2, rows)])
    bot = max(bot, top + 1)
    appmode = r.random() < .7
    if appmode: p('Q', 1); p('X', 'r;' + ';'.join(rect(rows, cols, top, bot) for _ in range(r.randrange(1, 4))))
    rects = None
    # what the columns hold, in some: a panel painted again in place, blanks, text that is on every row
    layout = []
    if r.random() < .5:
        x = 0
        while x < cols:
            w = r.randrange(1, 9); layout.append((x, min(cols, x + w), r.choice(['text', 'text', 'text', 'panel', 'blank', 'same', 'new']))); x += w
    def paint(a, b):
        for x0, x1, kind in layout:
            for y in range(a, b + 1):
                if kind == 'panel': p('W', y, x0, x1, 7000 + y, 0, 0, 257)
                if kind == 'blank': p('W', y, x0, x1, 32, 0, 0, 257)
                if kind == 'same': p('W', y, x0, x1, 109, 1, 0, 257)
                if kind == 'new': p('W', y, x0, x1, r.randrange(20000, 30000), 1, 0, 257)
    paint(0, rows - 1); p('F')
    for _ in range(r.randrange(20, 120)):
        k = r.random()
        if k < .30:
            us += r.choice([8333, 16667, 16667, 5000, 40000, 150000, 0]); p('T', us); p('F')
        elif k < .52:
            n = r.choice([1, 1, 1, 2, 3, -1, -1, -2, -3, r.randrange(-rows, rows) or 1])
            tt, bb = (top, bot) if r.random() < .9 else sorted((r.randrange(rows), r.randrange(rows)))
            orig = tt if r.random() < .92 else r.randrange(tt, bb + 1)
            p('S', tt, bb, orig, n)
            if appmode and r.random() < .8: p('X', f'm;{n*1000}' if r.random() < .5 else f'm;0;{n*1000};{r.choice([100, 100, 40, 0, 20000])}')
            if layout and r.random() < .9: paint(tt, bb)
            elif r.random() < .5:            # a side panel painted again in place
                w = r.randrange(1, max(2, cols // 2))
                for y in range(tt, bb + 1): p('W', y, 0, w, 5000 + y, r.choice([0, 0, 3]), 0, 257)
            if r.random() < .15:
                for y in range(tt, bb + 1):
                    if r.random() < .5: p('W', y, 0, cols, r.randrange(9000), 1, r.choice([0, 32]), 3)
        elif k < .62 and appmode:
            v = r.choice([500, -500, 1500, r.randrange(-9000, 9000), 30000])
            p('X', r.choice([f'm;{v};{-v};100', f'o;{v}', 'o;0', f'm;{v}', f'm;{v};5', f'm;0;{v};{r.randrange(300)}', 'o;', 'm;x', 'o;5,9', 'q', '', 'm;1;2;z', 'c'] if r.random() < .5 else [f'm;{v};{-v};100']))
        elif k < .625 and appmode:
            for _ in range(r.randrange(20, 50)): p('X', f'm;{r.randrange(-900, 900)};{r.randrange(-900, 900)};{r.randrange(50, 400)}'); us += 700; p('T', us)
        elif k < .68 and appmode:
            old = rects
            rects = [rect(rows, cols, top, bot) for _ in range(r.randrange(0, 10 if r.random() < .1 else 4))]
            if old and r.random() < .5: rects = (old + rects)[:9]
            if rects and r.random() < .2: rects.append(rects[0])
            p('X', 'r;' + ';'.join(rects) if rects else 'r')
        elif k < .71 and appmode:
            p('X', 'k;' + ';'.join(rect(rows, cols, top, bot) for _ in range(r.randrange(0, 4))))
        elif k < .80:
            y = r.randrange(rows); a = r.randrange(cols)
            p('W', y, a, r.randrange(a, cols) + 1, r.choice([32, 0, 109, r.randrange(9999)]), r.choice([0, 1]), r.choice([0, 0, 32, 2048]), r.choice([257, 3]))
        elif k < .83: p('M', int(r.random() < .4))
        elif k < .90 and not alt:
            p(r.choice('UUD'), r.choice([1, 3, 3, 10, rows, 80])); us += 3000; p('T', us)
        elif k < .94 and not alt:
            for _ in range(r.randrange(1, 9)):
                p('P', r.randrange(-900, 900), 23, int(r.random() < .7)); us += 8333; p('T', us); p('F')
            if r.random() < .8: p('L')
        elif k < .955: p('O') if not alt else p('I')
        elif k < .97: p('H', r.randrange(2))
        elif k < .98:
            if r.random() < .3: rows, cols = r.randrange(6, 40), r.randrange(8, 60); top = min(top, rows - 3); bot = min(bot, rows - 1); p('R', rows, cols)
        elif k < .985: alt = not alt; p('A', int(alt))
        elif k < .99: appmode = r.random() < .8; p('Q', int(appmode))
        else: p('I')
    p('M', 0); us += 25000000; p('T', us); p('F'); p('F')
    t = us // 1000
    if t > 1500000: t = 0
while len(out) < steps: session()
print('\n'.join(out))
