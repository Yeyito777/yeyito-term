# A script for real/ref.c and real/main.cbang from a recording, or from the
# scenes below, with a frame each PERIOD us: play.py FILE.rec|scenes|flood PERIOD REGIONS [SEED]
# With a seed the bytes arrive cut up elsewhere, and the user scrolls in between.
import json, random, re, sys
name, period, regions = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
r = random.Random(int(sys.argv[4])) if len(sys.argv) > 4 else None
size = {'nvim.rec': (30, 100), 'exocortex.rec': (30, 120)}.get(name.split('/')[-1], (24, 80))
print('Z', *size, regions)
now = 1000000
def frame():
    global now
    print('T', now); print('F'); now += period
def send(s):
    if s: print('B', s.hex())
def rest(ms):
    for _ in range(ms * 1000 // period + 1): frame()
if name == 'flood':
    # floods inside regions, far more lines than frames: what leaves is not copied until one shows it
    r = r or random.Random(1); say = lambda s: send(s.encode()); rows, cols = size
    say(''.join(f'first {i}\r\n' for i in range(60))); frame()
    top, bot = 5, 20
    for k in range(1500):
        k = r.random()
        if k < .04:
            top = r.randrange(1, rows - 3); bot = r.choice([top + 1, top + 3, r.randrange(top + 1, rows + 1), rows]); say(f'\x1b[{top};{bot}r')
        n = r.choice([1, 1, 2, 3, 7, bot - top, bot - top + 1, bot - top + 2, 40])
        line = lambda: f'\x1b[{r.randrange(30, 38)}m{r.randrange(10**6)} ' + 'x' * r.randrange(30) + '\x1b[m\r'
        what = r.choices('udSTLMertcwaifqoz', [30, 25, 6, 6, 4, 4, 5, 1, 3, 2, 1, 1, .5, 60, 1.5, 3, .2])[0]
        if what == 'u': say(f'\x1b[{bot};1H' + ''.join('\n' + line() for _ in range(n)))
        elif what == 'd': say(f'\x1b[{top};1H' + ''.join('\x1bM' + line() for _ in range(n)))
        elif what in 'ST': say(f'\x1b[{n}{what}')
        elif what in 'LM': say(f'\x1b[{r.choice([top, r.randrange(top, bot + 1)])};1H\x1b[{r.randrange(1, 5)}{what}')
        elif what == 'e': say(f'\x1b[{r.randrange(1, rows + 1)};{r.randrange(1, 60)}H' + line())
        elif what == 'r': print('R', rows - r.randrange(3), cols - r.randrange(9)); (r.random() < .5 and frame()); print('R', rows, cols); say(f'\x1b[{top};{bot}r')
        elif what == 't': say('\x1b[?2026h'); say(f'\x1b[{n}S'); frame(); say('\x1b[?2026l')
        elif what == 'c': say(r.choice(['\x1b[2J', '\x1b[3J', '\x1b[J']))
        elif what == 'w': frame(); print('U', r.randrange(1, 9)); frame(); say(f'\x1b[{bot};1H\n\n'); print('D', 99); frame()     # without the frames a resize just before or after leaves the C looking for a line it has freed
        elif what == 'q': say(f'\x1b[?2032{r.choice("hhl")}\x1b]2032;r;{top},1,{bot},{cols}\x07')
        elif what == 'o': say(f'\x1b[{r.randrange(1, 4)}S\x1b]2032;m;0;{r.randrange(-3000, 3001)};{r.choice([50, 100, 400])}\x07')
        elif what == 'z': say(f'\x1bc\x1b[{top};{bot}r')
        elif what == 'a': say('\x1b[?1049' + r.choice('hl') + f'\x1b[{top};{bot}r')
        elif what == 'i': say(f'\x1b[{r.randrange(top, bot + 1)};5H\x1b_Ga=T,f=24,s=1,v=1,c=4,r=2,q=2;/wAA\x1b\\' + r.choice(['', '\x1b_Ga=d,q=2\x1b\\']))
        else: [frame() for _ in range(r.choice([1, 1, 2, 9]))]
    say('\x1b[?1049l\x1b[r'); rest(200)
elif name != 'scenes':
    chunks = [json.loads(l) for l in open(name)]
    first = chunks[0]['t']
    # questions are left out: nobody would answer them here
    ask = re.compile(rb'\x1b\[[?>=]?[0-9;]*\$p|\x1b\[[>=]?[0-9]*[cn]|\x1b\[[>?]?[0-9;]*q|\x1b\][0-9;]*\?(\x07|\x1b\\)|\x1b\[\?u|\x1bP[^\x1b]*\x1b\\')
    base = now
    for c in chunks:
        at = base + int((c['t'] - first) * 1000)
        while now < at: frame()
        s = ask.sub(b'', c['s'].encode('latin-1'))
        if r:
            while len(s) > 1 and r.random() < .7:
                k = r.randrange(1, len(s)); send(s[:k]); s = s[k:]
                if r.random() < .3: frame()
        send(s)
        if r and r.random() < .02: print('R', size[0] - r.randrange(4), size[1] - r.randrange(9)); frame(); print('R', *size)
    rest(400)
else:
    say = lambda s: send(s.encode())
    def text(n, tag='line'):
        for i in range(n): say(f'\x1b[3{i % 8}m{tag} {i}\x1b[0m ' + 'word ' * (i * 5 % 13) + '\r\n')
    # a shell: output, the wheel, keys, output while scrolled up, back
    text(200); frame()
    for n in (3, 3, 3): print('U', n); frame()
    rest(150)
    for n in (22, 5): print('D', n); frame(); frame()
    rest(150); print('U', 60); frame(); text(5, 'more'); frame(); text(5, 'more'); rest(200); print('D', 500); rest(200)
    for i in range(30): print('P', 137 - i * 2, 1); frame()
    print('L'); rest(300)
    for i in range(12): print('P', -400, 0); frame()
    print('L'); rest(300)
    # a progress line below a region, as apt has: output scrolls above it
    say('\x1b7\x1b[1;23r\x1b8\x1b[1A'); frame()
    for i in range(12):
        text(1 + i % 3, 'unpacking'); say(f'\x1b7\x1b[24;1H\x1b[42;30mProgress: [{i * 8:3}%]\x1b[0m\x1b8')
        for _ in range(i % 4 + 1): frame()
    rest(150)
    # index, reverse index, SU, SD, insert and delete lines in a region, with a side panel
    say('\x1b[3;18r')
    for i, s in enumerate(['\x1b[18;1H\n', '\x1b[3;1H\x1bM', '\x1b[2S', '\x1b[3T', '\x1b[3;1H\x1b[2M', '\x1b[3;1H\x1b[L', '\x1b[7;1H\x1b[M', '\x1b[7;1H\x1b[3L', '\x1b[15S', '\x1b[99T']):
        say('\x1b[?2026h' + s); say(''.join(f'\x1b[{y};60H\x1b[7m| panel {y} \x1b[0m' for y in range(3, 19))); say('\x1b[?2026l')
        rest(40 if i % 2 else 130)
    say('\x1b[r'); text(3); rest(120)
    # the other screen, asking for it (DECSCLM), and a program that ends in the middle
    say('\x1b[?1049h\x1b[?4h\x1b[H' + '\r\n'.join(f'row {y} ' + 'x' * y for y in range(24))); frame()
    for n in (1, 1, 2, -3): say(f'\x1b[1;20r\x1b[{abs(n)}{"S" if n > 0 else "T"}\x1b[r'); frame(); frame()
    say('\x1b[1;20r\x1b[S\x1b[r'); frame(); say('\x1b[?1049l'); rest(100)
    say('\x1b[?1049h\x1b[?2032h\x1b]2032;r;1,1,20,80\x07\x1b[1;20r\x1b[2S\x1b[r\x1b]2032;m;0;2000;100\x07'); frame(); frame(); say('\x1bc'); rest(100); text(5); rest(50)
    # A four-column, two-row placement advances the cursor even without a display.
    send(b'\x1b[H\x1b_Ga=T,f=24,s=1,v=1,c=4,r=2,q=2;/wAA\x1b\\'); frame()
