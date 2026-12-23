# nvim's own bytes while a made-up text scrolls: python3 record_nvim.py >nvim.rec
# A recording: {"t": ms since the start, "s": the bytes as latin-1} on each line.
import fcntl, json, os, pty, select, struct, sys, tempfile, termios, time
rows, cols = 30, 100
text = '\n'.join(f'{i:3} ' + ' '.join(['the', 'quick', 'brown', 'fox', 'jumps', 'over'][(i * k) % 6] for k in range(1, i * 7 % 17)) for i in range(400))
f = tempfile.NamedTemporaryFile('w', suffix='.txt', delete=False); f.write(text); f.close()
pid, fd = pty.fork()
if pid == 0:
    os.environ.update(TERM='st-256color', COLORTERM='truecolor')
    os.execvp('nvim', ['nvim', '--clean', '-n', '-c', 'set mouse=a nomore number', f.name])
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack('HHHH', rows, cols, 0, 0))
start = time.time(); out = []
def drain(ms):
    until = time.time() + ms / 1000
    while (left := until - time.time()) > 0:
        if select.select([fd], [], [], left)[0]:
            try: data = os.read(fd, 65536)
            except OSError: return
            out.append({'t': round((time.time() - start) * 1000, 1), 's': data.decode('latin-1')})
drain(800)
wheel = '\033[<65;20;10M'; back = '\033[<64;20;10M'
for keys, ms in [('\x05', 40), ('\x05', 40), ('\x05', 200), ('\x04', 200), ('\x15', 60), ('\x06', 200), (wheel, 30), (wheel, 30), (wheel, 30), (back, 30), (back, 200), ('\x19', 30), ('\x19', 30),
                 ('jjjj', 100), (':vsplit\r', 150), ('\x05\x05', 200), ('\x04', 200), (':sp\r', 150), ('\x05', 40), ('\x05', 200), ('dd', 60), ('p', 60), ('O' + 'new line\033', 100), ('G', 100), ('gg', 200), (':qa!\r', 200)]:
    os.write(fd, keys.encode()); drain(ms)
os.unlink(f.name)
for x in out: print(json.dumps(x))
