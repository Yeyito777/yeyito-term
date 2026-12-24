"""The C st and the C! one on macOS, given the same events (drive.m), and what a
program in them receives compared.
    python3 mac.py CST CBANG TERM [WORDS in the names of groups, commas between [START [SECONDS]]]
CST is st.app's program, CBANG the cbang to run TERM with. The windows open on
workspace cbtest, which nobody looks at, and never take the keyboard. It stops
after SECONDS (30) and compares what there is; START is the step to begin with."""
import atexit, os, re, select, shlex, shutil, signal, socket, subprocess, sys, tempfile, threading, time

here = os.path.dirname(os.path.abspath(__file__))
os.environ['PATH'] = '/opt/homebrew/bin:' + os.environ['PATH']
SHIFT, CTRL, OPT, CMD, CAPS = 0x20002, 0x40001, 0x80020, 0x100008, 0x10000
PADKEY, FN = 0x200000, 0x800000
MODKEYS = [(SHIFT, 56), (CTRL, 59), (OPT, 58), (CMD, 55), (CAPS, 57)]
lib = tempfile.gettempdir() + '/st-drive-%d.dylib' % os.getpid()
subprocess.run(['clang', '-dynamiclib', '-fobjc-arc', '-w', '-framework', 'AppKit', here + '/drive.m', '-o', lib], check=True)


zero = time.time()


def note(*a):
    print('%5.1f' % (time.time() - zero), *a, flush=True)


@atexit.register
def leave():
    if os.path.exists(lib):
        os.unlink(lib)


def listen(path):
    s = socket.socket(socket.AF_UNIX)
    s.bind(path)
    s.listen(1)
    s.settimeout(8)
    return s


class Term:
    def __init__(self, name, command):
        self.name = name
        self.d = tempfile.mkdtemp(prefix='sta', dir='/tmp')
        inside, drive = listen(self.d + '/i'), listen(self.d + '/d')
        run = 'echo $$ > %s/pid; exec env DYLD_INSERT_LIBRARIES=%s DRIVE=%s/d SDL_AUDIODRIVER=dummy %s python3 %s/../desk_child.py %s/i > %s/log 2>&1' % (
            self.d, lib, self.d, command, here, self.d, self.d)
        subprocess.Popen(['aerospace', 'spawn', '--workspace', 'cbtest', '--', '/bin/sh', '-c', run], stdout=subprocess.DEVNULL)    # it stays until the terminal ends
        self.held = 0
        self.drive = self.s = None
        try:
            c = drive.accept()[0]
            c.settimeout(5)
            self.drive = c.makefile('rw')
            note(name, 'has the library')
            self.s = inside.accept()[0]
            note(name, 'runs its program')
        except TimeoutError:
            note(name, 'did not start:', open(self.d + '/log').read())
            self.end()
            raise
        time.sleep(1)
        note(name, 'first command:', self.do('mod', 56, 0))

    def do(self, *a):
        self.drive.write(' '.join(map(str, a)) + '\n')
        self.drive.flush()
        return self.drive.readline().strip()

    def read(self, quiet=0.05, most=1.5):
        got, end = b'', time.time() + most
        while time.time() < end and select.select([self.s], [], [], quiet)[0]:
            d = self.s.recv(1 << 20)
            if not d:
                break
            got += d
        return got

    def mode(self, text):
        self.read(0.01)
        self.s.sendall(b'\x1bc' + text.encode() + b'\x1b[c')
        got, end = b'', time.time() + 3
        while b'c' not in got and time.time() < end:
            got += self.read(0.02)

    def hold(self, mods):
        for bit, code in MODKEYS:
            if (mods ^ self.held) & bit & 0xff0000:
                self.held ^= bit
                self.do('mod', code, self.held)

    def key(self, code, mods, repeats=0):
        more = PADKEY | FN if code in (123, 124, 125, 126) else FN if code >= 96 else PADKEY if 65 <= code <= 92 else 0
        self.hold(mods)
        for t in [1] + [3] * repeats + [2]:
            self.do('key', code, mods | more, t)

    def end(self):
        try:
            os.kill(int(open(self.d + '/pid').read()), signal.SIGTERM)
        except ProcessLookupError:
            pass


named = {'Return': 36, 'Tab': 48, 'space': 49, 'Backspace': 51, 'Escape': 53, 'Home': 115, 'PageUp': 116, 'Delete': 117, 'End': 119, 'PageDown': 121,
         'Left': 123, 'Right': 124, 'Down': 125, 'Up': 126, 'F1': 122, 'F3': 99, 'F5': 96, 'F12': 111, 'F13': 105,
         'KP_1': 83, 'KP_Enter': 76, 'KP_Add': 69, 'KP_Period': 65}
plain = {'a': 0, 'c': 8, 'e': 14, 'z': 6, 'section': 10, '1': 18, '2': 19, '6': 22, '8': 28, '0': 29, 'minus': 27, 'equal': 24, 'bracketleft': 33,
         'backslash': 42, 'semicolon': 41, 'quote': 39, 'comma': 43, 'slash': 44, 'grave': 50}
modsets = {'': 0, 'shift+': SHIFT, 'ctrl+': CTRL, 'opt+': OPT, 'ctrl+shift+': CTRL | SHIFT, 'opt+shift+': OPT | SHIFT, 'ctrl+opt+': CTRL | OPT, 'caps+': CAPS}
own = [('shift+', 'Escape'), ('shift+', 'PageUp'), ('shift+', 'PageDown'), ('ctrl+shift+', 'c')]      # the terminal's, tried by themselves
keys = [('%s%s' % (m, k), 'key', c, f) for m, f in modsets.items() for k, c in {**plain, **named}.items() if (m, k) not in own]
keys += [('cmd+Escape', 'key', 53, CMD), ('cmd+x', 'key', 7, CMD), ('cmd+Left', 'key', 123, CMD), ('right shift', 'mods', 60, 0x20004),
         ('e held down', 'key', 14, 0, 5), ('Left held down', 'key', 123, 0, 3)]
P = [(3, 3), (100, 100), (101, 101), (400, 300)]
DOWN, UP, RDOWN, RUP, MOVE, DRAG, RDRAG = 1, 2, 3, 4, 5, 6, 7
mouse = [('%s%s at %d,%d' % (m, 'click', x, y), 'click', DOWN, UP, x, y, f) for m, f in modsets.items() if m != 'caps+' for x, y in P] + \
        [('right click', 'click', RDOWN, RUP, 200, 200, 0), ('move', 'mouse', MOVE, 220, 200, 0, 0), ('opt+move', 'mouse', MOVE, 320, 200, OPT, 0)] + \
        [('press', 'mouse', DOWN, 100, 100, 0, 1), ('drag', 'mouse', DRAG, 180, 130, 0, 1), ('drag', 'mouse', DRAG, 260, 130, SHIFT, 1), ('let go', 'mouse', UP, 260, 130, 0, 1)] + \
        [('%swheel %d' % (m, n), 'wheel', n, 200, 200, f) for m, f in [('', 0), ('shift+', SHIFT), ('opt+', OPT)] for n in (1, -1, 3, -12)] + \
        [('pad touched', 'pad', 5, 1, 0, 200, 200, 0)] + [('pad %d' % n, 'pad', n, 2, 0, 200, 200, 0) for n in (1, 5, 8, 9, 30, 100, -3, -20)] + \
        [('pad lifted', 'pad', 0, 4, 0, 200, 200, 0), ('pad lets go', 'pad', 14, 0, 1, 200, 200, 0), ('pad glides', 'pad', 12, 0, 2, 200, 200, 0), ('pad stops', 'pad', 0, 0, 3, 200, 200, 0)]
TEXT = '\x1b[H' + ''.join('row %d some-words here/and there  \u00e9\u4e2d end\r\n' % i for i in range(12))
select_ = [('a word', 'pick', [(DOWN, 60, 60, 0, 1), (UP, 60, 60, 0, 1), (DOWN, 60, 60, 0, 2), (UP, 60, 60, 0, 2)]),
           ('a line', 'pick', [(DOWN, 60, 60, 0, 1), (UP, 60, 60, 0, 1), (DOWN, 60, 60, 0, 2), (UP, 60, 60, 0, 2), (DOWN, 60, 60, 0, 3), (UP, 60, 60, 0, 3)]),
           ('a drag', 'pick', [(DOWN, 30, 30, 0, 1), (DRAG, 150, 70, 0, 1), (UP, 150, 90, 0, 1)]),
           ('words by dragging', 'pick', [(DOWN, 60, 60, 0, 1), (UP, 60, 60, 0, 1), (DOWN, 60, 60, 0, 2), (DRAG, 160, 100, 0, 2), (UP, 160, 100, 0, 2)]),
           ('a block', 'pick', [(DOWN, 30, 30, 0, 1), (DRAG, 150, 70, SHIFT, 1), (UP, 150, 90, SHIFT, 1)]),
           ('a block with opt', 'pick', [(DOWN, 30, 30, OPT, 1), (DRAG, 150, 70, OPT, 1), (UP, 150, 90, OPT, 1)]),
           ('all, by cmd+a', 'pickkey', 0)]
paste = [('cmd+v', 'key', 9, CMD), ('ctrl+shift+v', 'key', 9, CTRL | SHIFT), ('ctrl+v', 'key', 9, CTRL)]
glide = [('%s %d %d %d' % (how, n, a, b), how, n, a, b, 200, 200, 0) for how in ('pad', 'post')
         for n, a, b in ((5, 1, 0), (20, 2, 0), (9, 2, 0), (0, 4, 0), (14, 0, 1), (12, 0, 2), (3, 0, 2), (0, 0, 3))]
groups = {
    'glide': ('\x1b[?1002h\x1b[?1006h', glide),
    'keys': ('', keys), 'keys, full screen, application': ('\x1b[?1049h\x1b[?1h\x1b=', keys), 'keys, kitty': ('\x1b[?1049h\x1b[>3u', keys),
    'mouse, all motion': ('\x1b[?1003h\x1b[?1006h', mouse), 'mouse, old codes': ('\x1b[?1000h', mouse), 'mouse, buttons': ('\x1b[?1002h\x1b[?1006h', mouse),
    'paste event, pictures': ('\x1b[?5522h', [('png', 'picture', 'public.png'), ('tiff', 'picture', 'public.tiff'), ('jpeg', 'picture', 'public.jpeg'), ('gif', 'picture', 'com.compuserve.gif')]),
    'select': (TEXT, select_), 'paste': ('', paste), 'paste, bracketed': ('\x1b[?2004h', paste), 'paste event': ('\x1b[?5522h', paste),
}


def step(t, s):
    what = s[1]
    if what == 'key':
        t.key(*s[2:])
    elif what == 'mods':
        t.do('mod', s[2], s[3])
        t.do('mod', s[2], 0)
    elif what == 'click':
        t.hold(s[6] & 0xffffff)
        t.do('mouse', MOVE, s[4], s[5], s[6], 0)        # the pointer goes there first
        for kind in s[2:4]:
            t.do('mouse', kind, s[4], s[5], s[6], 1)
    elif what == 'mouse':
        t.hold(s[5])
        if s[2] == DOWN:
            t.do('mouse', MOVE, *s[3:6], 0)
        t.do(*s[1:])
    elif what in ('wheel', 'pad', 'post'):
        t.hold(s[-1])
        t.do('mouse', MOVE, *s[-3:], 0)
        return t.do(*s[1:])
    elif what == 'picture':
        t.do('put', s[2], '00')
        t.key(9, CMD)
        t.hold(0)
    elif what in ('pick', 'pickkey'):
        t.do('copy', '6e6f7468696e67')
        if what == 'pickkey':
            t.key(s[2], CMD)
        else:
            for kind, x, y, f, clicks in s[2]:
                t.hold(f)
                if kind == DOWN:
                    t.do('mouse', MOVE, x, y, f, 0)
                t.do('mouse', kind, x, y, f, clicks)
            time.sleep(0.05)
            t.key(8, CMD)
        t.hold(0)
        time.sleep(0.2)
        return bytes.fromhex(t.do('copied')).decode()


def run(t, only, res):
    begun = time.time()
    at = 0
    for name, (setup, steps) in groups.items():
        if not any(w in name for w in only.split(',')):
            continue
        t.hold(0)
        t.mode(setup)
        note(t.name, name)
        took.append('%s: %s from %.0f s' % (t.name, name, time.time() - begun))
        for s in steps:
            at += 1
            if at <= start:
                continue
            if time.time() - begun > most:
                took.append('%s: out of time at step %d, %s: %s' % (t.name, at - 1, name, s[0]))
                return
            if 'paste' in name:
                t.do('copy', 'copied\nt\u00e9\n'.encode().hex())
            said = step(t, s)
            heard = re.sub(rb':pw=[A-Za-z0-9+/=]+', b':pw=SECRET', t.read(0.15 if 'paste' in name else 0.035))
            res.append((name + ': ' + s[0], heard.replace(b'\x1b[200~\x1b[201~', b''), said if s[1].startswith('pick') else None, said))


only = sys.argv[4] if len(sys.argv) > 4 else ''
start = int(sys.argv[5]) if len(sys.argv) > 5 else 0
most = float(sys.argv[6]) if len(sys.argv) > 6 else 30
term = os.path.abspath(sys.argv[3])
commands = {'c': '%s -T mac-c -g 100x30 -e' % shlex.quote(sys.argv[1]),
            'cbang': '%s --many --fps 0 --bare --hidden --allow pty,clipboard,files %s -- -T mac-cbang -g 100x30 -e' % (shlex.quote(sys.argv[2]), shlex.quote(term))}
got = {'c': [], 'cbang': []}
took = []


def one(name):
    t = Term(name, commands[name])
    try:
        run(t, only, got[name])
    finally:
        t.end()
        time.sleep(0.5)
        log = open(t.d + '/log').read()
        if 'rror' in log or 'DRIVE' in log:     # DRIVE_LOG=1: each wheel event as the terminal's process gets it
            print(name, log[-6000:])
        shutil.rmtree(t.d)


threads = [threading.Thread(target=one, args=(n,)) for n in got]
for t in threads:
    t.start()
for t in threads:
    t.join()
print('\n'.join(sorted(took)))
bad = 0
for c, n in zip(got['c'], got['cbang']):
    if c[1:3] != n[1:3]:
        bad += 1
        print('%s\n    C   %r %r\n    C!  %r %r' % (c[0], c[1][:200], c[3], n[1][:200], n[3]))
print('%d of %d steps differ (%d and %d run, %d of the C with an answer)' % (bad, min(map(len, got.values())), len(got['c']), len(got['cbang']), sum(bool(c[1] or c[2]) for c in got['c'])))
sys.exit(bad > 0)
