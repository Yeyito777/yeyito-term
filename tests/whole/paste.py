"""The real X selections and a raw pty. python3 paste.py DIR (as built by setup.sh)."""
from contextlib import contextmanager
import os, signal, socket, subprocess, sys, tempfile, time
import pair

start = b'\x1b[200~'
end = b'\x1b[201~'


@contextmanager
def offer(t, selection, data, loops=0):
    atom = t.d.intern_atom(selection.upper())
    old = t.d.get_selection_owner(atom)
    p = subprocess.Popen(['xclip', '-quiet', '-loops', str(loops), '-in', '-selection', selection],
                         stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=t.env)
    try:
        with p.stdin:
            p.stdin.write(data)
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            owner = t.d.get_selection_owner(atom)
            if owner and owner != old:
                yield p
                return
            time.sleep(.01)
        raise AssertionError('no owner for ' + selection)
    finally:
        p.terminate()
        p.wait(5)


def read(t, expected, switch=None):
    deadline = time.monotonic() + 30
    at = 0
    while at < len(expected):
        t.s.settimeout(min(6, max(.1, deadline - time.monotonic())))
        try:
            data = t.s.recv(65536)
        except socket.timeout:
            raise AssertionError((at, len(expected), expected[at:at + 32]))
        assert data and expected[at:at + len(data)] == data, (at, data[:32], expected[at:at + 32])
        at += len(data)
        if switch:
            t.send(switch)
            switch = None
    assert not t.ask(b'')


def blocked(t, expected):
    # child.py stops reading its pty when its socket fills. Wait for two
    # further pastes to reach X, so the second starts with the queue full.
    t.x('key', 'ctrl+shift+v')
    t.s.settimeout(10)
    assert t.s.recv(len(start), socket.MSG_WAITALL) == start
    for text in (b'no room', b'still full'):
        with offer(t, 'primary', text, loops=1) as p:
            t.x('key', 'shift+Insert')
            assert p.wait(15) == 0

    # Once a little space is free, use a DSR reply to mark the end.
    got = bytearray()
    while len(got) < (1 << 20):
        chunk = t.s.recv(65536)
        assert chunk
        got.extend(chunk)
    t.send(b'\x1b[5n')
    while not got.endswith(b'\x1b[0n'):
        data = t.s.recv(65536)
        assert data
        got.extend(data)
    del got[-4:]
    # The last request may have completed after we resumed reading.
    last = start + b'still full' + end
    if got.endswith(last):
        del got[-len(last):]
    assert got.endswith(end), (len(got), got[-32:])
    del got[-len(end):]
    assert (48 << 20) - 12 <= len(got) < len(expected), len(got)
    assert expected.startswith(got)


def check(t):
    with offer(t, 'clipboard', 'one\ntwé\n'.encode()), offer(t, 'primary', b'selected'):
        t.x('key', 'ctrl+shift+v')
        read(t, 'one\rtwé\r'.encode())
        assert not t.ask(b'\x1b[?2004h')
        t.x('key', 'shift+Insert')
        read(t, start + b'selected' + end)

    data = (b'a' * 1023 + b'\n') * (50 * 1024)
    with offer(t, 'clipboard', data):
        text = data.replace(b'\n', b'\r')
        del data
        blocked(t, text)
        # Now read all 50 MiB, disabling bracketed mode after the first bytes.
        expected = start + text + end
        t.x('key', 'ctrl+shift+v')
        read(t, expected, b'\x1b[?2004l')


signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
with tempfile.TemporaryDirectory() as home:
    x = subprocess.Popen(['Xvfb', '-displayfd', '1', '-noreset', '-nolisten', 'tcp'], stdout=subprocess.PIPE)
    try:
        display = ':' + str(int(x.stdout.readline()))
        t = pair.Term('n', pair.ours(os.path.abspath(sys.argv[1]) + '/term'), display, (804, 604), home, ['play'])
        t.env.update(LC_ALL='C.UTF-8', SDL_VIDEODRIVER='x11')
        try:
            t.start()
            check(t)
        finally:
            t.stop()
    finally:
        x.terminate()
        x.wait()
print('clipboard and primary pastes reach the pty with the same bytes and brackets')
