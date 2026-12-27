"""Real X11 input through SDL and the pty, in a private disposable display.
    python3 compose.py DIR      (DIR/term as built by setup.sh)
"""
import os, re, subprocess, sys, tempfile, time
import pair

root = os.path.abspath(sys.argv[1])
# A rejected sequence and a cancelled one should type nothing. The last key
# gives us a positive end marker even when the terminal is slow.
keys = ('ntilde ccedilla dead_acute e dead_grave a dead_diaeresis u dead_circumflex o '
        'dead_acute shift+e dead_acute space dead_acute x dead_acute Escape '
        'Multi_key o c Multi_key p p ISO_Level3_Shift+2 ISO_Level3_Shift+e '
        'ISO_Level3_Shift+ntilde a ISO_Level3_Shift+shift+dead_acute c q').split()
expected = "ñçéàüôÉ'©日本@€ãčq"


def read_until(t, suffix):
    data = b''
    end = time.monotonic() + 5
    while not data.endswith(suffix) and time.monotonic() < end:
        data += t.read()
    assert data.endswith(suffix), data
    return data


def check(t, kitty):
    assert not t.ask(b'\x1b[>3u' if kitty else b'')
    # Start a composition before the first physical key release.
    if kitty:
        t.x('keydown', 'Multi_key', 'key', 'o', 'c', 'keyup', 'Multi_key')
    else:
        t.x('keydown', 'dead_acute', 'key', 'e', 'keyup', 'dead_acute')
    t.x('key', '--delay', 15, *keys)
    data = read_until(t, b'\x1b[113;1:3u' if kitty else b'q')
    if kitty:
        # Classic SDL still reports the physical releases for compose keys.
        # SDL3 leaves them out. Both must report the final plain q release.
        events = re.findall(rb'\x1b\[(\d+);(\d+):([13])u', data)
        assert b''.join(b'\x1b[%s;%s:%su' % e for e in events) == data, data
        assert events[-1:] == [(b'113', b'1', b'3')], data
        presses = [(int(code), int(mods)) for code, mods, kind in events if kind == b'1']
        assert presses == [(ord(c), 2 if c == 'É' else 1) for c in '©' + expected], data
    else:
        assert data == ('é' + expected).encode(), data


def after_alt(t, kitty):
    # SDL3 gives no text with Alt. The next j belongs to an independent
    # composition, which can arrive without a single key event.
    t.x('key', 'alt+j', 'dead_acute', 'j', 'q')
    data = read_until(t, b'\x1b[113;1:3u' if kitty else b'q')
    if kitty:
        presses = re.findall(rb'\x1b\[(\d+);(\d+):1u', data)
        assert presses == [(b'106', b'3'), (b'106', b'1'), (b'769', b'1'), (b'113', b'1')], data
    else:
        assert data == '\x1bjj\u0301q'.encode(), data


def repeat(t, kitty):
    # The held e finishes the accent once. Subsequent presses are plain e
    # and only the last release goes to the program.
    t.x('key', 'dead_acute', 'keydown', 'e')
    prefix = b'\x1b[233;1:1u' if kitty else 'é'.encode()
    plain = b'\x1b[101;1:1u' if kitty else b'e'
    try:
        data = read_until(t, plain * 2)
    finally:
        t.x('keyup', 'e', 'key', 'q')
    data += read_until(t, b'\x1b[113;1:3u' if kitty else b'q')
    suffix = b'\x1b[101;1:3u\x1b[113;1:1u\x1b[113;1:3u' if kitty else b'q'
    assert data == prefix + plain * data.count(plain) + suffix, data


with tempfile.TemporaryDirectory() as home:
    with open(home + '/.XCompose', 'w') as f:
        f.write('include "%L"\n<Multi_key> <p> <p> : "日本"\n')
    x = subprocess.Popen(['Xvfb', '-displayfd', '1', '-noreset', '-nolisten', 'tcp'], stdout=subprocess.PIPE)
    try:
        display = ':' + str(int(x.stdout.readline()))
        subprocess.run(['setxkbmap', '-display', display, '-layout', 'es', '-option', 'compose:menu'], check=True)
        for kitty in (False, True):
            t = pair.Term('n', pair.ours(root + '/term'), display, (804, 604), home, ['play'])
            t.env.update(LC_ALL='C.UTF-8', XMODIFIERS='@im=none', SDL_VIDEODRIVER='x11', XCOMPOSEFILE=home + '/.XCompose')
            try:
                t.start()
                check(t, kitty)
                after_alt(t, kitty)
                repeat(t, kitty)
            finally:
                t.stop()
    finally:
        x.terminate()
        x.wait()
print('dead keys and Compose give the same text in raw and kitty modes')
