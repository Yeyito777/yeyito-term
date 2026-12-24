"""Closing a terminal's window saves it, --from-save brings it back, its program's
end leaves nothing; and a hidden one costs little.
    python3 closing.py :N CBANGCOMMAND DATA
On a nested display without a window manager."""
import ctypes, glob, os, re, shlex, signal, struct, subprocess, sys, time

disp, command, data = sys.argv[1:4]
if disp == ':0':
    sys.exit('closing.py: not on the first display')
env = dict(os.environ, DISPLAY=disp, PS1='$ ', ENV='', SHELL='/bin/sh')
bad = 0


def out(*a):
    return subprocess.run(a, capture_output=True, text=True, env=env).stdout


def check(what, ok):
    global bad
    bad += not ok
    print('ok ' if ok else 'BAD', what)


def files(name='st-'):
    return sorted(os.path.basename(f) for f in glob.glob(data + '/' + name + '*'))


class Term:
    def __init__(self, title, *options):
        before = set(files())
        self.p = subprocess.Popen(shlex.split(command) + ['-T', title, *options], env=env, stdout=open('/dev/null', 'w'), stderr=subprocess.STDOUT, start_new_session=True)
        for _ in range(200):
            self.win = out('xdotool', 'search', '--onlyvisible', '--name', title).split('\n')[0]
            if self.win:
                break
            time.sleep(0.05)
        out('xdotool', 'windowfocus', self.win)
        time.sleep(1)
        self.save = re.sub('.*--from-save |"', '', out('xprop', '-id', self.win, '_DWM_SAVE_ARGV').strip())

    def type(self, text):
        out('xdotool', 'type', '--delay', '5', text)
        out('xdotool', 'key', 'Return')
        time.sleep(1.5)

    def ended(self):
        try:
            return self.p.wait(10)
        except subprocess.TimeoutExpired:
            return None

    def cpu(self, seconds):
        def used():
            total = 0
            for pid in [self.p.pid] + [int(x) for x in out('pgrep', '-P', str(self.p.pid)).split()]:
                if 'cbang' in open('/proc/%d/cmdline' % pid).read():
                    f = open('/proc/%d/stat' % pid).read().rsplit(')', 1)[1].split()
                    total += int(f[11]) + int(f[12])
            return total
        a = used()
        time.sleep(seconds)
        return (used() - a) / seconds


def close(win):
    """What a window manager sends when the user closes a window."""
    X = ctypes.CDLL('libX11.so.6')
    X.XOpenDisplay.restype = ctypes.c_void_p
    X.XInternAtom.restype = ctypes.c_ulong
    X.XInternAtom.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
    X.XSendEvent.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int, ctypes.c_long, ctypes.c_void_p]
    X.XCloseDisplay.argtypes = [ctypes.c_void_p]
    d = X.XOpenDisplay(disp.encode())
    e = (ctypes.c_long * 24)()          # type, serial, send_event, display, window, message_type, format, data
    e[0], e[4], e[5], e[6] = 33, win, X.XInternAtom(d, b'WM_PROTOCOLS', 0), 32
    e[7] = X.XInternAtom(d, b'WM_DELETE_WINDOW', 0)
    X.XSendEvent(d, win, 0, 0, e)
    X.XCloseDisplay(d)


# What terminals gone for long left goes away a while after a start, no more.
def old(name, age, *ends):
    for e in ends:
        with open(data + '/' + name + e, 'wb') as f:
            f.write(struct.pack('<4sii', b'STC!', 1, int(time.time() - age)) + bytes(60))


DAY = 86400
now = int(time.time() * 1000)
for i in range(60):
    old('st-%d-%d' % (now - 90 * DAY * 1000 + i, 40 + i), 90 * DAY, '.save', '.h0', '.h31')
old('st-%d-3' % (now - 80 * DAY * 1000), 0, '.h5')              # its main file is gone
keep = ['st-%d-200.save' % (now - 30 * DAY * 1000), 'st-%d-201.h2' % (now - DAY * 1000), 'st-notes.txt']
old(keep[0][:-5], DAY, '.save')
old(keep[1][:-3], 0, '.h2')
old(keep[2], 0, '')
s = Term('closing-s')
early = len(files())
begun = time.time()
while set(files()) != set(keep) | set(files(s.save)) and time.time() - begun < 25:
    time.sleep(0.1)
check('of %d files old ones are gone after %.1f s, the rest is there' % (early, time.time() - begun), early > 180 and set(files()) == set(keep) | set(files(s.save)))
s.type('exit 0')
s.ended()
for f in keep:
    os.unlink(data + '/' + f)

start = set(files())
a = Term('closing-a')
a.type('seq 3000')
close(int(a.win))
check('the window closes', a.ended() is not None)
check('with a save, %s' % a.save, a.save + '.save' in files())
size = sum(os.path.getsize(data + '/' + f) for f in files(a.save))

b = Term('closing-b', '--from-save', a.save)
check('it comes back under a new name, %s' % b.save, b.save and b.save != a.save)
time.sleep(1.5)
check('the old save is gone once there is a new one', not files(a.save) and files(b.save))
os.killpg(b.p.pid, signal.SIGTERM)
check('SIGTERM ends it', b.ended() is not None)
again = sum(os.path.getsize(data + '/' + f) for f in files(b.save))
check('and saves: %d bytes, %d before' % (again, size), again >= size * 0.95)

c = Term('closing-c', '--from-orphan')
time.sleep(1.5)
check('--from-orphan takes it', not files(b.save) and files(c.save))
c.type('while :; do echo $((i=i+1)); sleep 0.01; done')
seen = c.cpu(3)
out('xdotool', 'windowunmap', c.win)
time.sleep(0.5)
hidden = c.cpu(3)
out('xdotool', 'windowmap', c.win)
time.sleep(0.5)
print('    %.1f%% of a core while it prints 100 lines a second, %.1f%% hidden' % (seen, hidden))
check('hidden costs less', hidden < seen)
out('xdotool', 'windowfocus', c.win, 'key', 'ctrl+c')
time.sleep(0.5)
if len(sys.argv) > 4:
    out('import', '-window', c.win, sys.argv[4])
c.type('exit 0')
status = c.ended()
check('exit ends it, with status %s' % status, status == 0)
check('and leaves nothing', set(files()) == start and not files('copy-'))
sys.exit(bad > 0)
