# A script for overlay_c.c and overlay_main.cbang: python3 overlay_cases.py SEED STEPS
# z PX W H CW CH ROWS  font and window    g W H ROWS  resize    h HEX, H  the ssh name
# o HEX, O  a notification    t MS  time passes    :  opens the line    k KSYM STATE HEX  a key
import random, sys
R = random.Random(int(sys.argv[1]))
def key(k, t, s=0): print("k %x %d %s" % (k, s, t.encode().hex()))
WORDS = ["build", "ok", "é", "日本", "a b", "server.example.com", "x", "", "-", "done:  3"]
def zoom():
    px = R.choice([10, 13, 16, 17.5, 22, 30]); cw = int(px * .6) + 1; ch = int(px * 1.05) + 2; rows = R.choice([1, 5, 24, 50])
    print("z %s %d %d %d %d %d" % (px, R.randint(100, 2000), rows * ch + R.randint(-3, 30), cw, ch, rows))
    return ch
ch = zoom()
for _ in range(int(sys.argv[2])):
    k = R.random()
    if k < .02: ch = zoom()
    elif k < .08:
        rows = R.randint(1, 60); print("g %d %d %d" % (R.randint(50, 2000), rows * ch + R.randint(0, 30), rows))
    elif k < .12: print("h", " ".join(R.choice(WORDS) for _ in range(R.randint(1, 3))).encode().hex())
    elif k < .14: print("H")
    elif k < .3:
        opts = []
        for _ in range(R.choice([0, 0, 1, 2, 5])):
            opts.append(R.choice(["t=%d" % R.choice([1, 100, 3000, 0, -5, 60000]), "fg=#%06x" % R.randrange(1 << 24), "bg=#%06x" % R.randrange(1 << 24),
                "b=#%06x" % R.randrange(1 << 24), "ts=%s" % R.choice([12, 20, 28, "18.5", 0, -3]), "no=1", "junk", "=x", "t=", "bg=" + "x" * 70, "t=12ab"]))
        msg = "\n".join(" ".join(R.choice(WORDS) for _ in range(R.randint(0, 4))) for _ in range(R.choice([1, 1, 2, 3, 20])))
        if R.random() < .03: msg = "long " * 120
        print("o", (("\x1f".join(opts) + R.choice(["", "\x1f"]) + "\x1e" if opts else "") + msg).encode()[:900].hex())
    elif k < .31: print("O")
    elif k < .5: print("t %d" % R.choice([1, 10, 100, 500, 2000, 5000]))
    elif k < .6: print(":")
    elif k < .9:
        c = R.choice("abc éé日hlwb0$vviaxjk\"'"); key(ord(c) if ord(c) < 256 else 0x1000000 + ord(c), c)
    else: key(*R.choice([(0xff1b, "\x1b"), (0xff0d, "\r"), (0xff51, ""), (0xff08, "\x08"), (0xff52, "")]))
