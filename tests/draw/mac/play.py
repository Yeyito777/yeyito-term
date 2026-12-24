"""Plays a recording into the terminal it runs in: play.py FILE DIR NAME EVERY. At
every EVERY seconds of it says so (DIR/NAME.N) and waits for DIR/go.N, so that two
terminals are pictured with the same behind them."""
import os, sys, termios, threading, time, tty
rec, d, name, every = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])
tty.setraw(0)
def drain():
    while os.read(0, 4096): pass
threading.Thread(target=drain, daemon=True).start()
def meet(n):
    open('%s/%s.%s' % (d, name, n), 'w').close(); end = time.time() + 30
    while not os.path.exists('%s/go.%s' % (d, n)) and time.time() < end: time.sleep(.004)
lines = [l.split() for l in open(rec)]
time.sleep(.6); s = os.get_terminal_size(); open('%s/%s.size' % (d, name), 'w').write('%dx%d' % (s.columns, s.lines)); meet('start')
start = time.time(); n = 1
for ms, b in lines:
    while int(ms) >= n * every * 1000:
        time.sleep(max(0, start + n * every - time.time())); t = time.time(); meet(n); start += time.time() - t; n += 1
    time.sleep(max(0, start + int(ms) / 1000 - time.time()))
    b = bytes.fromhex(b)
    while b: b = b[os.write(1, b):]
meet(n); open('%s/%s.end' % (d, name), 'w').close(); time.sleep(60)
