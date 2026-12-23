"""The C st and the C! one in a nested desktop, given the same real keys, mouse
and clipboard, and what a program in them receives compared.
    python3 desk.py :N :M CSTCOMMAND CBANGCOMMAND [WORD in the name of a group]
Each has a desktop of its own, so both run at the same time. Never on a
display somebody uses."""
import os, re, select, shlex, signal, socket, subprocess, sys, tempfile, threading, time

here = os.path.dirname(os.path.abspath(__file__))
if ':0' in sys.argv[1:3]:
    sys.exit('desk.py: not on the first display')


class Term:
    def x(self, *a):
        return subprocess.run(['xdotool', *map(str, a)], capture_output=True, text=True, env=self.env).stdout.strip()

    def __init__(self, name, display, command):
        self.env = dict(os.environ, DISPLAY=display)
        d = tempfile.mkdtemp()
        server = socket.socket(socket.AF_UNIX)
        server.bind(d + '/s')
        server.listen(1)
        server.settimeout(60)
        self.title = 'desk-%s-%d' % (name, os.getpid())
        self.p = subprocess.Popen(shlex.split(command.replace('TITLE', self.title)) + ['python3', here + '/desk_child.py', d + '/s'],
                                  stdout=open('/tmp/desk-%s.log' % name, 'w'), stderr=subprocess.STDOUT, start_new_session=True, env=self.env)
        self.s = server.accept()[0]
        for _ in range(100):
            self.win = self.x('search', '--name', self.title).split('\n')[0]
            if self.win:
                break
            time.sleep(0.05)
        self.x('windowsize', self.win, 900, 600, 'windowmove', self.win, 300, 200)
        time.sleep(0.4)
        self.shape = self.x('getwindowgeometry', self.win)

    def read(self, quiet=0.04, most=1.5):
        got, end = b'', time.time() + most
        self.late = 0
        begun = time.time()
        while time.time() < end and select.select([self.s], [], [], quiet)[0]:
            d = self.s.recv(1 << 20)
            if not d:
                break
            if not got:
                self.late = time.time() - begun
            got += d
        return got

    def mode(self, text):
        """Send escape codes and wait until they are handled."""
        self.read(0.01)
        self.s.sendall(b'\x1bc' + text.encode() + b'\x1b[c')
        end = time.time() + 3
        got = b''
        while b'c' not in got and time.time() < end:
            got += self.read(0.02)

    def focus(self):
        self.x('windowraise', self.win, 'windowfocus', self.win)
        time.sleep(0.15)


W = 'WINDOW'
letters = ['a', 'z', 'shift+a', 'shift+Z', '1', 'shift+1', 'space', 'eacute', 'udiaeresis', 'EuroSign']
named = ['Return', 'Tab', 'shift+Tab', 'BackSpace', 'Escape', 'Delete', 'Insert', 'Home', 'End', 'Prior', 'Next', 'Up', 'Down', 'Left', 'Right',
         'F1', 'F5', 'F12', 'F13', 'KP_1', 'KP_Enter', 'KP_Add', 'KP_Home', 'Menu', 'Pause']
WMS = ['e', 'c', '2', '4', '8', 'space', 'Return', 'Tab']      # dwm's own with alt
mods = ['ctrl', 'alt', 'shift', 'ctrl+shift', 'ctrl+alt', 'super', 'alt+shift']
keys = letters + named + [m + '+' + k for m in mods for k in ['a', 'e', 'c', '2', '4', '8', 'slash', 'minus', 'bracketleft', 'space', 'Return',
        'BackSpace', 'Tab', 'Up', 'End', 'F3', 'Delete', 'KP_5']
        if (m, k) not in [('super', 'minus'), ('ctrl+shift', 'c')] and not ('alt' in m and k in WMS)] + ['Shift_R', 'ctrl+1', 'ctrl+9', 'ctrl+0', 'shift+Escape', 'shift+Escape']
mouse = [['mousemove', '--window', W, X, Y] for X, Y in [(3, 3), (100, 100), (101, 101), (899, 599), (450, 300)]] + \
        [['click', b] for b in (1, 2, 3, 4, 5, 6, 7, 8, 9)] + \
        [['mousedown', 1], ['mousemove', '--window', W, 200, 200], ['mousemove', '--window', W, 260, 220], ['mouseup', 1]] + \
        [['keydown', m] for m in ('ctrl',)] + [['click', 1], ['mousemove', '--window', W, 280, 220], ['keyup', 'ctrl']] + \
        [['keydown', 'shift'], ['click', 3], ['mousemove', '--window', W, 300, 220], ['click', 4], ['keyup', 'shift'], ['mousemove', '--window', W, 310, 260]] + \
        [['keydown', 'alt'], ['mousemove', '--window', W, 330, 260], ['keyup', 'alt']]
paste = [['key', 'ctrl+shift+v'], ['key', 'shift+Insert'], ['click', 2]]
K = [['key', k] for k in keys]
groups = {
    'keys': ('', K),
    'keys, full screen, application': ('\x1b[?1049h\x1b[?1h\x1b=', K),
    'keys, kitty': ('\x1b[?1049h\x1b[>3u', K),
    'mouse, all motion': ('\x1b[?1003h\x1b[?1006h', mouse),
    'mouse, old codes': ('\x1b[?1000h', mouse),
    'mouse, buttons and modifier reports': ('\x1b[?1002h\x1b[?1006h\x1b[?7778h', mouse),
    'focus': ('\x1b[?1004h', [['windowfocus', 'root'], ['windowfocus', W], ['windowfocus', 'root'], ['windowfocus', W]]),
    'paste': ('', paste),
    'paste, bracketed': ('\x1b[?2004h', paste),
    'paste event': ('\x1b[?5522h', paste + [['key', 'ctrl+v']]),
}


def clip(t, which, text):
    p = subprocess.Popen(['xclip', '-selection', which, '-i'], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=t.env)
    p.communicate(text.encode())


def run(t, only, res, late):
    t.focus()
    root = t.x('search', '--onlyvisible', '.*').split('\n')[0]
    for name, (setup, steps) in groups.items():
        if only not in name:
            continue
        if 'paste' in name:
            clip(t, 'clipboard', 'copied\nté\n')
            clip(t, 'primary', 'picked')
        t.mode(setup)
        t.x('mousemove', '--window', t.win, 5, 5)
        t.read()
        for s in steps:
            if s[0] == 'key' and t.x('getwindowfocus') != t.win:
                print(name, 'lost the keyboard before', s)
                t.focus()
            t.x(*[t.win if a == W else root if a == 'root' else a for a in s])
            heard = re.sub(rb':pw=[A-Za-z0-9+/=]+', b':pw=SECRET', t.read(0.08))
            # The C pastes nothing once more when the first is done.
            res.append((name + ': ' + ' '.join(map(str, s)), heard.replace(b'\x1b[200~\x1b[201~', b'')))
            if res[-1][1]:
                late.append(t.late * 1000)


only = sys.argv[5] if len(sys.argv) > 5 else ''
got = {'c': [], 'cbang': []}
late = {'c': [], 'cbang': []}


def one(name, display, command):
    t = Term(name, display, command)
    print(name, t.shape.replace('\n', ' '))
    try:
        run(t, only, got[name], late[name])
    finally:
        os.killpg(t.p.pid, signal.SIGTERM)


threads = [threading.Thread(target=one, args=a) for a in (('c', sys.argv[1], sys.argv[3]), ('cbang', sys.argv[2], sys.argv[4]))]
for t in threads:
    t.start()
for t in threads:
    t.join()
bad = 0
for (what, c), (_, n) in zip(got['c'], got['cbang']):
    if c != n:
        bad += 1
        print('%s\n    C   %r\n    C!  %r' % (what, c[:300], n[:300]))
print('%d of %d steps differ (%d and %d run)' % (bad, min(map(len, got.values())), len(got['c']), len(got['cbang'])))
for name, ms in late.items():
    ms.sort()
    if ms:
        print('%s: %d answers, the first byte after %.1f ms (median), %.1f (90%%), %.1f (last)' % (name, len(ms), ms[len(ms) // 2], ms[len(ms) * 9 // 10], ms[-1]))
sys.exit(bad > 0)
