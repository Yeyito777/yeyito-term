# The states of nav_c.c and nav_main.cbang, line by line. Where the C crashed (it
# reads beyond its lines when a screen shrank) the comparison ends.
#   python3 nav_cmp.py C_STATES CBANG_STATES SCRIPT NAME
import sys
want, got, script = (open(f, encoding="utf8", errors="replace").read().split("\n")[:-1] for f in sys.argv[1:4])
if want and len(want) < len(script): want.pop()     # cut off in the middle
for i, w in enumerate(want):
    g = got[i] if i < len(got) else "nothing"
    if w == g: continue
    print("nav: differs from the C (%s) at line %d, after" % (sys.argv[4], i + 1))
    print("   " + "\n   ".join(x[:300] for x in script[max(0, i - 4):i + 1]))
    if i: print("  before:", want[i - 1])
    for x, y in zip(w.split(" | "), g.split(" | ")):
        if x != y: print("  C : %s\n  C!: %s" % (x, y))
    sys.exit(1)
if len(want) < 1000: sys.exit("nav: the C gave only %d states (%s)" % (len(want), sys.argv[4]))
print("nav: %s: %d keys, output and resizes, the state after each as the C's" % (sys.argv[4], len(want)))
