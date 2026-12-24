# python3 regex_cmp.py CASES C_ANSWERS CBANG_ANSWERS
# Not compared: where glibc crashed, and a range that ends in a character beyond
# ASCII, as [é-日], which glibc refuses and nav/regex.cbang takes.
import re, sys
cases, want, got = (open(f, encoding="utf8", errors="replace").read().split("\n") for f in sys.argv[1:4])
bad = skipped = 0
for i, w in enumerate(want[:-1]):
    pattern = cases[2 * i]
    if w.endswith("glibc") or (w == "bad" and re.search("-[^\0-\x7f]", pattern)): skipped += 1; continue
    if i < len(got) and w == got[i]: continue
    bad += 1
    if bad <= 5: print("regex: %s on [%s]\n  C : %s\n  C!: %s" % (pattern, cases[2 * i + 1], w, got[i] if i < len(got) else "nothing"))
if bad: sys.exit("regex: %d of %d differ from glibc" % (bad, len(want) - 1))
print("regex: %d patterns and lines, the matches of glibc (%d of its own faults left out)" % (len(want) - 1 - skipped, skipped))
