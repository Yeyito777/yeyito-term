# Whether two outputs of the video test say the same: C CB. One thing may differ
# by when a decoder's thread got there, and is counted: of pictures that come late,
# how many are seen for an instant and how many passed over (not how many in all).
# And where a program says another rate than its sound has, which is counted too:
# the C plays and counts by what was said, too slow or too fast; the C! by the sound.
# While a picture is not drawn yet the C! looks again every 10 ms (player_due), where
# the C may wait longer: counted as well.
# A clip that ends without a picture has ended when the decoder's thread has said so,
# at a look later than in the C on a busy machine: at most twice, one that hangs is wrong.
import re, sys
a, b = (open(x, errors='replace').read().splitlines() for x in sys.argv[1:3])
waits = late = 0
bad = 0; off = 0; loose = 0; said = 0; held = 0; ends = 0
RATES = 22050, 44100, 48000
def misjudged(c, own): return c != own and any(abs(own * a / b - c) <= 30 for a in RATES for b in RATES if a != b)
def read(s):
    m = re.search(r' pos=(-?\d+)', s); n = re.search(r' shown=(\d+) dropped=(\d+)', s)
    if not m or not n: return None
    return s.replace(m[0], '').replace(n[0], ''), int(m[1]), int(n[1]), int(n[2])
for n in range(max(len(a), len(b))):
    x = a[n] if n < len(a) else '(nothing)'; y = b[n] if n < len(b) else '(nothing)'
    p, q = read(x), read(y)
    if x != y and not (p and q): p = None
    u, v = (re.fullmatch(r'(\d+) due (-?\d+)', s) for s in (x, y))
    if u and v and u[1] == v[1]:        # milliseconds until the next look, rounded up
        d = abs(int(u[2]) - int(v[2]))
        waits += 1
        if int(v[2]) == 10 and int(u[2]) > 11: held += 1; continue
        late += d > 1                   # a refresh sooner or later, at a boundary
        if late <= 2 + waits // 20: continue
    if p and q and p[0] == q[0] and p[2] + p[3] == q[2] + q[3] and abs(p[2] - q[2]) <= 4:
        d = abs(p[1] - q[1])
        if d <= 1500:
            off = max(off, d)
            loose += p[2] != q[2]
            continue
        if p[2:] == q[2:] and p[1] > 0 and misjudged(p[1], q[1]): said += 1; continue
    elif x == y: continue
    if p and q and ends < 2 and p[1:] == (0, 0, 0) and q[1:] == (-1, 0, 0) and p[0].replace('state=ended', 'state=buffering') == q[0]: ends += 1; continue
    bad += 1
    if bad <= 6: print('line', n, '\n  C  ', x, '\n  C! ', y)
print("%d lines, %d differ; positions within %d us, %d by timing; %d waits, %d of them apart, %d sooner for a picture not drawn%s%s" % (len(a), bad, off, loose, waits, late, held, "; %d ended a look later" % ends if ends else "", "; %d at a wrong rate that was stated" % said if said else ""))
sys.exit(bad > 0)
