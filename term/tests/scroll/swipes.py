# swipes.py REFRESH_MS SWIPES.json LOG...: trackpad swipes, from the frame logs of
# the C st or this one (mac/run.py with SWIPES=all; the json is its .cpu file).
# Two questions: does every refresh get one frame, and does each frame move as
# far as the ones around it. The second only for the gentle swipes: the log has
# what is left of a row, so half a row or more in a frame cannot be told.
# Before a swipe settles nothing moves for 60 ms: the C draws that picture again and again, this one does not.
import sys, json
R = float(sys.argv[1]); parts = [k for k in json.load(open(sys.argv[2])) if 'points' in k]
q = lambda v, p: sorted(v)[min(len(v) - 1, int(p * len(v)))]
for f in sys.argv[3:]:
    G, g = [], []
    for l in open(f):
        l = [float(x) for x in l.split()]
        if g and l[1] - g[-1][1] > 150: G.append(g); g = []
        g.append(l)
    G.append(g); G = [g for g in G if len(g) > 20]
    print(f, len(G), 'swipes, of', len(parts))
    for name, g in zip(parts, G):
        t = [l[1] for l in g]; d = [(b - a) / R for a, b in zip(t, t[1:])]
        n = [sum(x < .5 for x in d), sum(.5 <= x < 1.5 for x in d), sum(x >= 1.5 for x in d)]
        s = f'{name:18} {len(g):4} frames; refreshes with one {n[1]}, with two {n[0]}, without {sum(round(x) - 1 for x in d if x >= 1.5)}; gap 5% 50% 95% most ' + ' '.join(f'{q(d, p) * R:.2f}' for p in (.05, .5, .95, 1))
        if int(name.split()[0]) < 9:
            m = [(b[2] - a[2] + .5) % 1 - .5 for a, b in zip(g, g[1:])]; m = m[:-14]     # not the settling at the end
            near = [sorted(m[max(0, i - 3):i + 4], key=abs)[len(m[max(0, i - 3):i + 4]) // 2] for i in range(len(m))]
            k = [a / b for a, b in zip(m, near) if abs(b) > .05]
            s += f'; of {len(k)} moves: none {sum(x < .25 for x in k)}, short {sum(.25 <= x < .7 for x in k)}, even {sum(.7 <= x <= 1.3 for x in k)}, long {sum(x > 1.3 for x in k)}; in all {sum(m):.2f} rows'
        print(s)
