# compare.py still DIR N DISPLAY DISPLAY Y Y | move DIR: what the C st and this one showed
import sys, collections
import numpy as np
what, D = sys.argv[1:3]
bad = 0
if what == 'still':
    # goes through the steps of still.py. A picture at rest has all the time a
    # busy machine takes: the pair is taken again until it matches, five seconds at most.
    import subprocess as sp, time
    from PIL import Image
    n = int(sys.argv[3]); on = {'c': sys.argv[4], 'cb': sys.argv[5]}; ya, yb = int(sys.argv[6]) + 2, int(sys.argv[7]) + 2
    def read(f):
        try: return open(f).read().strip()
        except OSError: return ''
    for s in range(n):
        open(f'{D}/step', 'w').write(f'{s}\n'); t = time.monotonic()
        while any(read(f'{D}/step_done_{k}') != str(s) for k in on) and time.monotonic() < t + 10: time.sleep(.02)
        time.sleep(.25); t = time.monotonic()
        while True:
            for p in [sp.Popen([f'{D}/grab', x, f'{D}/still_{k}{s}.ppm']) for k, x in on.items()]: p.wait()
            a, b = (np.asarray(Image.open(f'{D}/still_{k}{s}.ppm').convert('RGB')) for k in on)
            # each where its window is. The pointer rests at the right edge.
            a, b = a[ya:ya + 1034, 2:1850], b[yb:yb + 1034, 2:1850]; d = np.maximum(a, b) - np.minimum(a, b)
            # the C never clears what glyphs leave on the window's first row of pixels: it gets stronger with each frame
            d[0][a[0] > b[0]] = 0
            if d.max() <= 1 or time.monotonic() > t + 5: break
            time.sleep(.3)
        if d.max() > 1:
            bad += 1; ys, xs, _ = np.nonzero(d > 1); print(f'still {s}: {len(ys)} values differ, x {xs.min()+2}-{xs.max()+2} y {ys.min()+ya}-{ys.max()+ya}, by up to {d.max()}')
    print(f'still: {n - bad} of {n} pictures the same')
else:
    rests, seen = {}, {}
    for k in ('c', 'cb'):
        ph = [l.split(None, 1) for l in open(f'{D}/phase_{k}')]; ph = [(float(a), b.strip()) for a, b in ph]; at = {n: a for a, n in ph}
        G = [[float(x) for x in l.split()] for l in open(f'{D}/{k}.col')]
        L = np.array([[float(x) for x in l.split()] for l in open(f'{D}/{k}.log')]); t = L[:, 1]
        if k == 'cb': t = t + ph[-1][0] - t[-1]         # its clock starts with the program: tied at the last frame
        rests[k] = [(int(x[1]), int(x[2])) for x, y in zip(G, G[1:]) if y[0] - x[0] > 600 and x[1] >= 0 and at['wheel and pages'] <= x[0] < at['app mode']]
        seen[k] = [(int(x[1]), int(x[2])) for x in G if at['wheel and pages'] <= x[0]]
        if ph[-1][1] != 'end' or G[-1][0] < ph[-1][0]: bad += 1; print(k, 'was not recorded to its end')
        for (a, n), (b, _) in zip(ph, ph[1:]):
            g = [x for x in G if a <= x[0] < b and x[1] >= 0]
            back = sum((q[1] + 1) * 20.3 - q[2] < (p[1] + 1) * 20.3 - p[2] - 2 for p, q in zip(g, g[1:]))
            if n != 'wheel and pages':
                bad += back
                if n != 'decsclm bursts of 6' and any(x[3] for x in g): bad += 1; print(k, n, 'rows out of order')
            f = lambda v: 'ms apart, 5% 50% 95% most: ' + ' '.join(f'{x:5.1f}' for x in np.percentile(v, [5, 50, 95, 100])) if len(v) else '-'
            d = np.diff(t[(t >= a) & (t < b)]); h = np.diff([x[0] for x in g])
            print(f'{k:2} {n:27} back {back if n != "wheel and pages" else "-"}  frames {len(d):4} {f(d[d < 45])}  | shown {len(h):4} {f(h[h < 45])}')
    # In app mode frames come when the app sends them. Before that, the log's times are the refreshes frames belong to. A glide's first frame comes at once, between two.
    t = t[t < at['app mode']]; p = np.median(np.diff(t)); one = missed = double = 0
    for i in range(2, len(t)):
        if t[i] - t[i - 2] > 60: continue               # a glide's beginning
        k = (t[i] - t[i - 1]) / p
        if k < .5: double += 1
        elif k < 1.5: one += 1
        else: missed += round(k) - 1
    print(f'cb: glides of its own: a refresh each {p:.2f} ms; {one} frames one refresh after the last, {missed} refreshes without one, {double} with two')
    # Where one rests the other's picture was too, in the same order. A busy machine makes any rest look short.
    def among(few, many): i = iter(many); return all(x in i for x in few)
    same = len(rests['c']) > 3 and among(rests['c'], seen['cb']) and among(rests['cb'], seen['c']); bad += not same
    print('the wheel and pages come to rest', 'at the same places' if same else f'elsewhere: {rests}')
sys.exit(bad > 0)
