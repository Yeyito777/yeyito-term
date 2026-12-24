#!/usr/bin/env python3
"""Ordinary programs, recorded once, so that two terminals can be shown the same:
record.py NAME OUT COLSxROWS SECONDS. OUT holds lines "ms hex". NAME is one of the
programs below. Their questions to the terminal are answered as st answers."""
import fcntl, os, pty, re, select, struct, sys, termios, time
name, out, size, seconds = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])
cols, rows = map(int, size.split('x')); here = os.path.dirname(os.path.abspath(__file__))
src = os.environ.get('SRC', '.')          # a directory with C sources to look at
def typed(s, t=.09): return [(t, c) for c in s]
def keys(k, n, t=.12): return [(t, k)] * n
down, up = '\x1b[B', '\x1b[A'
nvim = ['nvim', '-n', '-i', 'NONE']
edit = (keys('j', 25) + keys('\x04', 4, .5) + typed('/static\r') + keys('n', 6, .4) + typed('oint total = 0;   /* a new line */') + [(.5, '\x1b')] + keys('u', 1, .5)
        + typed(':vsplit\r') + keys('\x06', 5, .5) + typed('Vjjjj') + [(1, '\x1b')] + typed(':%s/int/long/g\r') + [(1.5, 'u')] + keys('\x19', 12) + typed('gg') + keys('\x05', 20)
        + typed(':set list number\r') + keys('w', 30, .08) + typed('ciwchanged') + [(.5, '\x1b')] + typed(':only\r') + keys('\x02', 3, .5) + keys('zz', 1) + typed('G') + keys('k', 30, .06))
shell = ['zsh', '-f']
prompt = "PS1='%F{cyan}%~%f %F{green}$%f '\r"
def run(c, wait=1.0): return typed(c, .05) + [(.1, '\r'), (wait, '')]
log = "python3 %s/buildlog.py" % here
progs = {
    'nvim': (nvim + [src + '/st.c'], [(1.5, '')] + edit),
    'less': (shell, run(prompt) + run('clear') + run('ls -lG ' + src, 1.5) + run('less ' + src + '/x.c', 1) + keys(' ', 6, .6) + keys(down, 30, .08) + keys('b', 3, .6) + typed('/Window\r') + keys('n', 5, .5) + typed('G') + [(1, 'q')]
             + run(log + ' 6', 8) + run('bat --color=always --paging=never ' + src + '/arg.h ' + src + '/win.h', 2) + run('git --no-pager -C ' + src + ' log --oneline --graph --color -40', 2) + run('git --no-pager -C ' + src + ' diff --color HEAD~3 HEAD | tail -60', 2)),
    'btop': (['btop', '-p', '1'], [(6, '')] + keys(down, 12, .3) + [(4, '\x1b')] + [(3, 'm')] * 2 + [(4, 'q')]),
    'pictures': (shell, run(prompt) + run('clear') + run('python3 %s/../pics.py 14 33' % here, 3) + run('clear', 2) + run('echo between', 1) + run('python3 %s/../pics.py 20 10' % here, 3) + run('seq 1 30', 3) + run('ls -lG ' + src + ' | tail -20', 3)),
    'tmux': (['tmux', '-L', 'stdraw%d' % os.getpid(), '-f', '/dev/null', 'new', 'zsh -f'], [(1, '')] + run('clear') + run(log + ' 40', .5) + [(.5, '\x02%'), (1, '')] + run('btop -p 1', 5) + [(.5, '\x02"'), (1, '')] + run('nvim -n -i NONE ' + src + '/st.h', 1.5)
             + keys('j', 40, .15) + keys('\x04', 3, .7) + [(.7, '\x02o')] * 4 + keys('\x02[', 1) + keys('k', 40, .1) + [(1, 'q')]),
}
cmd, script = progs[name]
pid, fd = pty.fork()
if pid == 0:
    os.environ.update(TERM='st-256color', COLORTERM='truecolor', SHELL='/bin/zsh', LC_ALL='en_US.UTF-8', HISTFILE='/dev/null', LESSHISTFILE='-')
    os.execvp(cmd[0], cmd)
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack('4H', rows, cols, 0, 0))
start = time.time(); at = start; i = 0; o = open(out, 'w'); total = 0
while time.time() - start < seconds:
    now = time.time()
    if now >= at + script[i % len(script)][0]:
        k = script[i % len(script)][1]; at = now
        if i >= len(script) and name in ('btop',) and k == 'q': k = ''
        if k: os.write(fd, k.encode())
        i += 1
    if not select.select([fd], [], [], .01)[0]: continue
    try: b = os.read(fd, 65536)
    except OSError: break
    if not b: break
    total += len(b); o.write('%d %s\n' % ((time.time() - start) * 1000, b.hex()))
    if b'\x1b[c' in b or b'\x1b[0c' in b: os.write(fd, b'\x1b[?6c')
    if b'\x1b]11;?' in b: os.write(fd, b'\x1b]11;rgb:00/05/0f\x1b\\')
    if b'\x1b[5n' in b: os.write(fd, b'\x1b[0n')
print(name, '%.0f s,' % (time.time() - start), total, 'bytes,', i, 'keys')
try: os.kill(pid, 9)
except OSError: pass
if name == 'tmux': os.system('tmux -L stdraw%d kill-server 2>/dev/null' % os.getpid())
