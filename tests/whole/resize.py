"""Exercise actual window resizes through the PTY. Run with resize.py DIR (DIR/term as in setup.sh)."""
import os, re, subprocess, sys, tempfile, time
import pair


def geometry(t):
    reply = t.ask(b'\033[14t\033[16t')
    match = re.fullmatch(rb'\033\[4;(\d+);(\d+)t\033\[6;(\d+);(\d+)t', reply)
    assert match, reply
    h, w, ch, cw = map(int, match.groups())
    return w // cw, h // ch, cw, ch


def sized(t, width, height, expected):
    t.w.configure(width=width, height=height)
    t.d.sync()
    end = time.monotonic() + 5
    while time.monotonic() < end:
        if geometry(t) == expected:
            return
    raise AssertionError((geometry(t), expected))


def check(t):
    cols, rows, cw, ch = initial = geometry(t)
    w, h = 4 + cols * cw, 4 + rows * ch
    sized(t, w, h, initial)
    t.ask('abc日X'.encode())
    sized(t, 4 + 4 * cw, h, (4, rows, cw, ch))
    assert t.ask(b'Y\033[6n') == b'\033[2;4R'
    sized(t, w, h, initial)
    result = t.ask(b'\033[6n')
    assert result == b'\033[1;8R', result
    # A one-pixel change doesn't change the grid or notify the application.
    t.ask(b'\033[2;6r\033[6;1H')
    t.w.configure(width=w + 1)
    t.d.sync()
    # Wait for an input event queued after the ConfigureNotify.
    t.x('key', 'q')
    end = time.monotonic() + 5
    while time.monotonic() < end:
        if t.read() == b'q':
            break
    else:
        raise AssertionError('missing key after resize')
    assert geometry(t) == initial
    result = t.ask(b'\n\033[6n')
    assert result == b'\033[6;1R', result


with tempfile.TemporaryDirectory() as home:
    x = subprocess.Popen(['Xvfb', '-displayfd', '1', '-noreset', '-nolisten', 'tcp'], stdout=subprocess.PIPE)
    try:
        display = ':' + str(int(x.stdout.readline()))
        t = pair.Term('n', pair.ours(os.path.abspath(sys.argv[1]) + '/term'), display, (804, 604), home, ['play'])
        try:
            t.start()
            check(t)
        finally:
            t.stop()
    finally:
        x.terminate()
        x.wait()
print('resize: wide text and scrolling margins stay the same')
