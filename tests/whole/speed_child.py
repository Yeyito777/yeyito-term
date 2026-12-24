"""Inside a terminal: writes files and says how long the terminal took to read
them. speed_child.py SOCKET, then file names over the socket."""
import os, socket, sys, termios, time, tty

s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
was = termios.tcgetattr(0)
tty.setraw(0)
for name in s.makefile():
    d = memoryview(open(name.strip(), 'rb').read() + b'\x1b[m\x1b[5n')
    t = time.perf_counter()
    while d:
        d = d[os.write(1, d[:1 << 16]):]
    got = b''
    while not got.endswith(b'\x1b[0n'):
        got += os.read(0, 100)
    s.sendall(b'%f\n' % (time.perf_counter() - t))
termios.tcsetattr(0, termios.TCSANOW, was)
print('\x1b[2J\x1b[H', end='', flush=True)
os.execvp('cat', ['cat'])
