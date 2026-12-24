"""What a window manager and the program inside see of a new terminal's window:
the C st and the C! one, side by side.
    python3 window.py :N CSTCOMMAND CBANGCOMMAND
The display is a nested one without a window manager, never one somebody uses.
The commands get their options appended."""
import os, re, shlex, subprocess, sys, tempfile, time
from multiprocessing.pool import ThreadPool

disp = sys.argv[1]
if disp == ':0':
    sys.exit('window.py: not on the first display')
env = dict(os.environ, DISPLAY=disp)
env.pop('WINDOWID', None)
subprocess.run(['xprop', '-root', '-f', '_MOTIF_WM_HINTS', '32c', '-set', '_MOTIF_WM_HINTS', '0'], env=env)


def out(*a):
    return subprocess.run(a, capture_output=True, text=True, env=env).stdout


def wait(f, most=20):
    end = time.time() + most
    while time.time() < end:
        v = f()
        if v:
            return v
        time.sleep(0.05)


class Term:
    n = 0

    def __init__(self, command, options, script):
        Term.n += 1
        self.title = 'win-%d-%d' % (os.getpid(), Term.n)
        self.dir = tempfile.mkdtemp()
        self.file = self.dir + '/out'
        args = ['-T', self.title, *options]
        if script:
            args += ['-e', 'sh', '-c', script.replace('OUT', self.file)]
        self.begun = time.time()
        self.p = subprocess.Popen(shlex.split(command) + args, env=env, stdout=open(self.dir + '/log', 'w'), stderr=subprocess.STDOUT, start_new_session=True)

    def facts(self):
        self.win = wait(lambda: out('xdotool', 'search', '--onlyvisible', '--name', self.title).split('\n')[0]) or '0'
        self.took = time.time() - self.begun
        said = wait(lambda: os.path.exists(self.file) and open(self.file).read())
        time.sleep(0.4)
        p = out('xprop', '-id', self.win)
        g = dict(l.split('=') for l in out('xdotool', 'getwindowgeometry', '--shell', self.win).split() if '=' in l)
        get = lambda e: (re.search(e, p) or ['', '-'])[1].strip()
        return {
            'size': '%sx%s' % (g.get('WIDTH'), g.get('HEIGHT')),
            'place': '%s,%s' % (g.get('X'), g.get('Y')),
            'class': get(r'WM_CLASS\(STRING\) = (.*)'),
            'least': get(r'program specified minimum size: (.*)'),
            'most': get(r'program specified maximum size: (.*)'),
            'name': get(r'_NET_WM_NAME\(UTF8_STRING\) = (.*)').replace(self.title, 'TITLE'),
            'icon': get(r'_NET_WM_ICON_NAME\(UTF8_STRING\) = (.*)').replace(self.title, 'TITLE'),
            'float': get(r'(WM_TRANSIENT_FOR)'),
            'inside': (said or '-').replace(self.win, 'WINDOW').replace('\n', ' '),
        }

    def end(self):
        try:
            return self.p.wait(10)
        except subprocess.TimeoutExpired:
            self.p.kill()
            return 'still there'


INSIDE = 'W=0; trap "W=1\\$W" WINCH; stty size > OUT.x; sleep 0.7; echo signals $W >> OUT.x; stty size >> OUT.x; echo $WINDOWID $TERM $COLORTERM >> OUT.x; env | grep -c "^SDL_" >> OUT.x; mv OUT.x OUT; sleep 2; exit 3'
bad = 0
cases =  ([], ['-g', '100x30+50+40'], ['-g', '61x17', '-i'], ['-g', '70x20-30-40'], ['-g', '70x20+11-0'], ['-g', '-0+9'], ['-g', '=60x10+33'], ['-n', 'nam', '-c', 'Cla'], ['-f', 'JetBrains Mono:pixelsize=22'])


def both(options):
    terms = [Term(c, options, INSIDE) for c in sys.argv[2:4]]
    facts = [t.facts() for t in terms]
    for t, f in zip(terms, facts):
        f['status'] = t.end()
    return options, terms, facts


for options, terms, facts in ThreadPool(3).imap(both, cases):
    print(options or 'plain', ' the window came after %.2f s, %.2f s' % (terms[0].took, terms[1].took), facts[1] if not options else '')
    for k in facts[0]:
        if facts[0][k] != facts[1][k]:
            bad += 1
            print('   %-7s C %-30s C! %s' % (k, facts[0][k], facts[1][k]))
    log = open(terms[1].dir + '/log').read()
    if 'rror' in log:
        print(log[-600:])
print(bad, 'differences')
