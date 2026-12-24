# first.py CB.log CB.drive.given: from the first event after a rest to
# the first frame that shows a movement, on the Mac (mac/run.py with SWIPES=mix).
# A notch's first frame is where the text was, its second one moves; a swipe's
# first one moves. The log's clock starts with the program: during a swipe a
# frame is drawn at each event, and the quickest of those ties the two.
import bisect, sys
q = lambda v, p: sorted(v)[min(len(v) - 1, int(p * len(v)))]
L = [[float(x) for x in l.split()] for l in open(sys.argv[1])]
E = [(float(l.split()[0]), l.split()[2:]) for l in open(sys.argv[2])]
G, g = [], []
for l in L + [[0, 1e12] + [0] * 5]:
    if g and (l[1] - g[-1][1] > 100 or g[-1][2] == 0): G.append(g); g = []
    if l[2] or g: g.append(l)
begun = lambda l: l[1] + l[6]
F = [begun(l) for l in L]
pads = [e for e, w in E if w[0] == 'pad' and w[1] != '0']
# the offset that puts the most frames just after an event
D = sorted(f - e for f in F[:200] for e in pads[:200]); best = max(range(len(D)), key=lambda i: bisect.bisect(D, D[i] + .3) - i); o = D[best]
def report(name, starts, k):
    first, moved, seen = [], [], []
    for e in starts:
        s = next((g for g in G if -1 < begun(g[0]) - o - e < 60), None)
        if s and len(s) > k: first.append(begun(s[0]) - o - e); moved.append(begun(s[k]) - o - e); seen.append(s[k][1] - o - e)
    f = lambda v: ' '.join(f'{q(v, p):.2f}' for p in (.05, .5, .95, 1))
    print(f'{name}: {len(first)} of {len(starts)}; ms after the event, 5% 50% 95% most: first frame begun {f(first)}; first moved frame begun {f(moved)}, for the refresh at {f(seen)}')
report('swipes', [e for e, w in E if w[0] == 'pad' and w[2] == '1'], 0)
n = [e for e, w in E if w[0] in ('up', 'down')]
report('notches', [e for i, e in enumerate(n) if (i == 0 or e - n[i - 1] > 200) and (i + 1 == len(n) or n[i + 1] - e > 200)], 1)
