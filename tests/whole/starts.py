"""Starts the terminal N times, writes to it for a second and looks whether the
last picture gets to the window:
    starts.py DIR N       CBANG names another cbang
CBANG_TEST_PRESENT_STALL_MS=150: the display is slow for the first frames."""
import os, signal, sys, time
import pair
signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))         # the desktop is stopped all the same
D, n = os.path.abspath(sys.argv[1]), int(sys.argv[2])
nest = 'starts%d' % os.getpid()
bad, took = 0, []
try:
    dpy = pair.desktop(nest)
    for i in range(n):
        t = pair.Term('n', pair.ours(D + '/term') + ['-i'], dpy, (964, 804), D + '/homen', ['play'])
        t.start()
        for k in range(20):
            t.send(b'hello %d\r\n' % k)
            time.sleep(0.05)
        t.ask(b'\x1b[48;2;200;0;0m\x1b[2J')        # all red
        begun = end = time.time()
        red = lambda: (t.shot()[5:-5, 5:-5, 0] == 200).mean() > 0.9
        while time.time() < end + 5 and not red():
            time.sleep(0.02)
        bad += not red()
        took.append(time.time() - begun)
        t.stop()
finally:
    pair.no_desktop(nest)
print(f'{bad} of {n} windows never showed the last picture; it came after {sorted(took)[len(took) // 2] * 1000:.0f} ms (median), {max(took) * 1000:.0f} (last)')
sys.exit(bad > 0)
