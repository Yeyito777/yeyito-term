"""Inside the terminal: what arrives goes to the socket, and back."""
import os, select, socket, sys, tty
tty.setraw(0)
s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
while True:
    r = select.select([0, s], [], [])[0]
    if 0 in r:
        d = os.read(0, 65536)
        if not d:
            break
        s.sendall(d)
    if s in r:
        d = s.recv(65536)
        if not d:
            break
        os.write(1, d)
