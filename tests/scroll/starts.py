# starts.py REFRESH_MS LOG...: how glides begin, from C! frame logs. A glide's
# first frame comes at once, between two refreshes; from then on every frame
# belongs to the refresh after the last one's, a whole number of them later.
import sys
R = float(sys.argv[1]); n = {}; bad = []; late = {}; first = []; rest = [0, 0, 0]; glides = 0; off = 0
for f in sys.argv[2:]:
    L = [[float(x) for x in l.split()] for l in open(f)]; g = []
    def end():
        global glides, off
        if len(g) < 7 or g[0][2] % 1: return       # a swipe begins within a row
        glides += 1; t = [l[1] for l in g]; d = [(b - a) / R for a, b in zip(t, t[1:])]
        for i, x in enumerate(d):
            k = 'double' if x < .5 else 'even' if x < 1.5 else 'missing'
            if i < 5: n.setdefault(i + 1, {'double': 0, 'even': 0, 'missing': 0, 'off': 0, 'gaps': []}); n[i + 1][k] += 1; n[i + 1]['gaps'].append(x * R); n[i + 1]['off'] += abs(x - round(x)) > .08
            else:
                off += abs(x - round(x)) > .08; rest[('double', 'even', 'missing').index(k)] += 1
        for i, l in enumerate(g[:6]): late.setdefault(i + 1, []).append(l[6])
    for l in L:
        if g and (l[1] - g[-1][1] > 60 or l[2] == 0 and l[3] == 0): end(); g = []
        if l[2] or l[3]: g.append(l)
    end()
q = lambda v, p: sorted(v)[min(len(v) - 1, int(p * len(v)))]
print(f'{glides} glides; a refresh each {R} ms')
for i, k in n.items(): print(f"frame {i} to {i+1}: even {k['even']}, doubled {k['double']}, missing {k['missing']}, not whole refreshes {k['off']}; gap 5% 50% 95% most {q(k['gaps'], .05):.2f} {q(k['gaps'], .5):.2f} {q(k['gaps'], .95):.2f} {max(k['gaps']):.2f}; frame {i} begun after its refresh: 50% 95% most {q(late[i], .5):.2f} {q(late[i], .95):.2f} {max(late[i]):.2f}")
print(f'after those: even {rest[1]}, doubled {rest[0]}, missing {rest[2]}, not whole refreshes {off}')
