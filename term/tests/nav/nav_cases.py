# Scripts for nav_c.c and nav_main.cbang: random screens, histories and keys.
#   python3 nav_cases.py SEED STEPS > script
# n COLS ROWS  a new terminal    w HEX   the program writes    r COLS ROWS  resize
# k KSYM STATE HEX  a key and its text    s, e  the mouse selects
# i 0|1  whether the selection has a picture    p  a paste is done
import random, sys
seed, steps = int(sys.argv[1]), int(sys.argv[2])
R = random.Random(seed)
out = []

def w(s): out.append("w " + s.encode("utf-8", "surrogateescape").hex())
def key(k, state=0, text=None):
    if text is None: text = chr(k) if 32 <= k < 127 else ""
    out.append("k %x %d %s" % (k, state, text.encode().hex()))
SPECIAL = {"esc": (0xff1b, "\x1b"), "ret": (0xff0d, "\r"), "bs": (0xff08, "\x08"), "left": (0xff51, ""), "up": (0xff52, ""),
    "right": (0xff53, ""), "down": (0xff54, ""), "home": (0xff50, ""), "end": (0xff57, ""), "del": (0xffff, "\x7f"),
    "shift": (0xffe1, ""), "tab": (0xff09, "\t"), "pgup": (0xff55, ""), "pgdn": (0xff56, ""), "kpent": (0xff8d, "\r")}
def sp(name, state=0): key(SPECIAL[name][0], state, SPECIAL[name][1])
def char(c):
    u = ord(c)
    key(u if u < 256 else 0x1000000 + u, 1 if c.isupper() else 0, c)

WORDS = ["foo", "bar", "a", "b", "ab", "abc", "the", "x_y", "foo.bar", "(a b)", "[x]", "{ y }", "\"q r\"", "'s'", "`t u`", "<v>",
    "f(g(h), i)", "error:", "/usr/bin", "--flag", "1234", "é", "日本", "naïve", "$x", "50%", "a\u3000b", "ok\u00a0no", "\u2028", ";;", "()", "\"a \"b\"", "((x) y", "\U0001f600"]
PROMPTS = ["% ", "$ ", "# ", "> ", "[me]% ", "~/src $ ", "root# ", "a 25% /x "]
def text(n): return " ".join(R.choice(WORDS) for _ in range(R.randint(0, n))) + R.choice(["", "", " ", "   "])
def output():
    k = R.random()
    if k < .5: return "\r\n".join(text(R.choice([2, 6, 20])) for _ in range(R.choice([1, 2, 5, 12]))) + "\r\n"
    if k < .75: return "\r\n" + R.choice(PROMPTS) + text(4)
    if k < .8: return "\x1b[%d;%dH" % (R.randint(1, 26), R.randint(1, 80))
    if k < .84: return "\x1b[%d%s" % (R.randint(0, 5), R.choice("ABCDJKLMPX@"))
    if k < .87: return "\x1b[%d;%dr" % (R.randint(1, 5), R.randint(5, 24))
    if k < .89: return "\x1b[r"
    if k < .91: return R.choice(["\x1b[?1049h", "\x1b[?1049l", "\x1b[?1049l", "\x1b[?47h", "\x1b[?47l"])
    if k < .92: return "\x1b[2J\x1b[H"
    return text(2)
def osc():
    return "\x1b]777;" + R.choice(["vim-mode;enter", "vim-mode;enter", "vim-mode;exit", "cursor;%d" % R.randint(0, 12), "cursor;%d" % R.randint(0, 3),
        "cursor;200", "cursor;-1", "visual;start;%d;char" % R.randint(0, 9), "visual;start;%d;line" % R.randint(0, 9), "visual;end"]) + "\x07"

MOTIONS = "hhhjjjkkkkllllwwweeebbbWEB00$$^^GHMLnN{}{}{}"
PATTERNS = ["foo", "a", "b+", "a.c", "[ab]+", "^foo", "o$", "x|y", "zzz", "(a|b)c", "\\.", "é", "日", "[[:digit:]]+", " ", "\\bfoo", "\\<b", "o*", "(", "a{2", "^", "qqq", "e.*r", "FOO", "1234"]
def command(kinds):
    c = R.choice([":", "/", "/", "?"]) if kinds is None else kinds
    char(c)
    if R.random() < .5:
        for x in (R.choice(PATTERNS) if c != ":" else R.choice(["noh", "noh", "nope", "notify hi", "notify -t 5 \"a \\\"b\\\"\" c", "notify -bg #fff -ts 3 -x y",
            "notify", "notify ", "notify -t", "notify -t 3", "notify \"\"", "notify -b red hey", "notify -b", "notify -t 1 \"\" x", "notify -fg \"a \\\"b\" m", "notifyx", "a é b", " noh"])): char(x)
    for _ in range(R.choice([0, 0, 3, 12, 40])): line_key()
    if R.random() < .7: sp(R.choice(["ret", "ret", "ret", "esc", "kpent"]))
    if R.random() < .7: sp("esc", R.choice([0, 1]))
LINE = "hhllwwbbeeWBE0$fF;,xddccyyDCiaIAvokjp\"'`(){}[]<>bBiwaw"
def line_key():
    k = R.random()
    if k < .55: char(R.choice(LINE))
    elif k < .65: char(R.choice("  ab.é日(\"'_-"))
    elif k < .8: sp("esc")
    elif k < .97: sp(R.choice(["bs", "left", "right", "up", "down", "home", "end", "del", "bs", "up", "shift", "tab"]))
    else: key(R.choice([0x61, 0x77, 0x75]), 4, R.choice("\x01\x17\x15"))

# The command line's normal and visual mode, on text with something to edit.
EDITS = ["foo (bar [x, y]) \"q r\" baz", "a.b  c_d\te 'x y' `z` ", "{ a { b } c } <v w>", "é 日本 naïve, (日)", "noh", "((a) b", "\"one \"two\" three", "", "x", "  lead", "f(a, b, a)  \t end"]
def edit():
    char(":")
    for x in R.choice(EDITS): char(x) if x != "\t" else sp("tab")
    for x in R.choice(EDITS)[:R.choice([0, 0, 5, 40])]: char(x) if x != "\t" else sp("tab")
    sp("esc")
    for _ in range(R.choice([3, 10, 30])):
        k = R.random()
        if k < .3: char(R.choice("hlwbeWBE0$hlwb"))
        elif k < .4: char(R.choice("fF")); char(R.choice("ab() .é日x\"q"))
        elif k < .45: char(R.choice(";,"))
        elif k < .6: char(R.choice("dcy")); char(R.choice("wWeEbBdcy;,hl$0"))
        elif k < .75: char(R.choice("dcyv")); char(R.choice("ia")); char(R.choice("wW\"'`()b{}B[]<>z"))
        elif k < .8: char(R.choice("dcy")); char(R.choice("fF")); char(R.choice("ab() é日x\"q"))
        elif k < .87: char("v"); [char(R.choice("hlwbeo0$;W")) for _ in range(R.randint(0, 4))]; char(R.choice("ydxcvo")) if R.random() < .8 else sp(R.choice(["del", "esc"]))
        elif k < .93: char(R.choice("xDCiaIAkjx"))
        elif k < .97: sp(R.choice(["left", "right", "up", "down", "home", "end", "del", "bs"]))
        else: char(R.choice(" (\"aé"))
        if R.random() < .3: sp("esc")
    if R.random() < .8: sp("ret")
    if R.random() < .7: sp("esc", 1)

# zsh selecting on its prompt, and going up out of it.
def zsh():
    w("\r\n" + R.choice(PROMPTS[:6]) + text(5)); w("\x1b]777;vim-mode;enter\x07"); w("\x1b]777;cursor;%d\x07" % R.randint(0, 9))
    for _ in range(R.randint(0, 2)): char(R.choice("wbhl"))
    w("\x1b]777;visual;start;%d;%s\x07" % (R.randint(0, 9), R.choice(["char", "line"])))
    for _ in range(R.randint(0, 3)): w("\x1b]777;cursor;%d\x07" % R.randint(0, 12))
    for _ in range(R.randint(0, 5)): char(R.choice("kkjj{}ggGvVywb")) if R.random() < .8 else key(ord(R.choice("ubv")), 4, "\x01")
    if R.random() < .6: w("\x1b]777;visual;end\x07")

def nav():
    k = R.random()
    if k < .5:
        for _ in range(R.choice([1, 1, 1, 4])): char(R.choice(MOTIONS))
    elif k < .56: key(ord(R.choice("uudeyfbvvv1234567890-x")), 4, "\x01")
    elif k < .62: char(R.choice("vvV"))
    elif k < .67: char(R.choice("ia")); char(R.choice("wW\"'`()b{}B[]<>x"))
    elif k < .73: char(R.choice("fF")); (char(R.choice("abo.(é ")) if R.random() < .9 else sp("esc"))
    elif k < .76: char(R.choice(";,"))
    elif k < .80: char("g"); char(R.choice("ggggx"))
    elif k < .86: char("y"); char(R.choice("yyyywj"))
    elif k < .89: sp(R.choice(["esc", "left", "right", "up", "down", "ret", "bs", "home", "end", "pgup", "pgdn", "shift", "tab"]))
    elif k < .92: char(R.choice("pPiaIAoOxXdDcCsSrRuzZtT:/?123456789%*#q"))
    elif k < .925: sp("esc", 1)
    elif k < .96: command(None)
    else: char(R.choice("nN"))

def fresh():
    out.append("n %d %d" % (R.choice([80, 80, 20, 7, 40, 132]), R.choice([24, 24, 5, 3, 12, 50])))
    out.append("i %d" % R.choice([0, 0, 0, 0, 0, 0, 0, 1, 2]))
    for _ in range(R.choice([0, 1, 4, 30])): w(output())
# Selecting on a line with quotes, brackets and blanks.
OBJ = ["a  b   c", "\"one\" two \"three\"", "'a' b 'c d'", "x (a (b) c) y", "f(g(h), [i]) {j}", "<a <b> c> d", "`p` q `r", "  lead  ", "()", "\"\"", "日本 (é 日) x"]
def objects():
    w("\r\n" + "  ".join(R.choice(OBJ) for _ in range(R.randint(1, 4))) + "\r\n$ "); sp("esc", 1)
    if R.random() < .8: char("k")
    for _ in range(8):
        char(R.choice("0$wbelh")); [char(R.choice("wlhbe")) for _ in range(R.randint(0, 5))]
        char("v"); char(R.choice("ia")); char(R.choice("wwW\"'`()b{}B[]<>x")); char(R.choice("yyvvd;"))
        if R.random() < .2: sp("esc")

# One seed in two is mostly about one thing.
MOSTLY = {1: edit, 3: objects, 5: zsh, 7: edit}.get(seed % 8)
fresh()
while len(out) < steps:
    k = R.random()
    if MOSTLY and k > .8: MOSTLY(); continue
    if k < .02: fresh()
    elif k < .10:
        w(output())
    elif k < .11: w(osc())
    elif k < .115: out.append("r %d %d" % (R.choice([80, 60, 20, 100]), R.choice([24, 10, 5, 40])))
    elif k < .12: out.append("s %d %d %d" % (R.randint(0, 6), R.randint(0, 2), R.randint(0, 2))); out.append("e %d %d %d %d" % (R.randint(0, 6), R.randint(0, 2), R.randint(1, 2), R.randint(0, 1)))
    elif k < .125: out.append("p")
    elif k < .14: sp("esc", 1)
    elif k < .143: edit()
    elif k < .146: zsh()
    elif k < .17:
        w("\r\n" + R.choice(PROMPTS) + text(5)); w("\x1b]777;vim-mode;enter\x07"); w("\x1b]777;cursor;%d\x07" % R.randint(0, 9))
    else: nav()
print("\n".join(out[:steps]))
