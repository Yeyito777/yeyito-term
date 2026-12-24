"""For cost.py, in the terminal it measures: stretch.py DIR NAME REC:FROM:TO... Each
stretch of a recording at its own speed, after all that came before it at once."""
import os, sys, termios, threading, time, tty
d, name = sys.argv[1:3]
tty.setraw(0)
def drain():
    while os.read(0, 4096): pass
threading.Thread(target=drain, daemon=True).start()
def meet(n):
    open('%s/%s.%s' % (d, name, n), 'w').close(); end = time.time() + 20
    while not os.path.exists('%s/go.%s' % (d, n)) and time.time() < end: time.sleep(.003)
def put(b):
    while b: b = b[os.write(1, b):]
time.sleep(.4)
for k, a in enumerate(sys.argv[3:]):
    rec, a, b = a.rsplit(':', 2); a, b = float(a) * 1000, float(b) * 1000
    lines = [(int(t), bytes.fromhex(h)) for t, h in (l.split() for l in open(rec))]
    put(b'\x1bc' + b''.join(h for t, h in lines if t < a)); time.sleep(.8); meet('a%d' % k); start = time.time()
    for t, h in lines:
        if a <= t < b: time.sleep(max(0, start + (t - a) / 1000 - time.time())); put(h)
    time.sleep(max(0, start + (b - a) / 1000 - time.time())); meet('b%d' % k)
time.sleep(30)
