"""Inside a terminal: child.py SOCKET play | child.py SOCKET run COMMAND...
play: what comes from the socket is written to the terminal, and what the
terminal sends goes back. run: the command in a pty between the two, and all
it writes goes to the socket as well: that is how a session is recorded."""
import fcntl, os, pty, select, signal, socket, sys, termios, tty

s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
tty.setraw(0)


def write(fd, d):
    while d:
        d = d[os.write(fd, d):]


if sys.argv[2] == 'play':
    while True:
        r = select.select([0, s], [], [])[0]
        if 0 in r:
            d = os.read(0, 65536)
            if not d:
                break
            s.sendall(d)
        if s in r:
            d = s.recv(1 << 18)
            if not d:
                break
            write(1, d)
    sys.exit()

size = fcntl.ioctl(0, termios.TIOCGWINSZ, b'\0' * 8)
pid, fd = pty.fork()
if pid == 0:
    fcntl.ioctl(0, termios.TIOCSWINSZ, size)
    os.execvp(sys.argv[3], sys.argv[3:])


def sized(*_):
    fcntl.ioctl(fd, termios.TIOCSWINSZ, fcntl.ioctl(0, termios.TIOCGWINSZ, b'\0' * 8))
    os.kill(pid, signal.SIGWINCH)


signal.signal(signal.SIGWINCH, sized)
try:
    while True:
        r = select.select([0, fd], [], [])[0]
        if 0 in r:
            write(fd, os.read(0, 65536))
        if fd in r:
            d = os.read(fd, 65536)
            s.sendall(d)
            write(1, d)
except OSError:         # the command is done; the last picture stays
    s.sendall(b'')
signal.pause()
