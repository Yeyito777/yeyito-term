"""Keys and mouse that come faster than the terminal looks at them: what a
program in each terminal is told has to be the same, and in the same order.
    fast.py DIR [RUNS [WORD in a case's name]]
In every second run the terminal is stopped meanwhile, as on a machine that is
too busy to let it run, and finds everything at once."""
import os, re, signal, sys, time
import pair
D, runs = os.path.abspath(sys.argv[1]), int((sys.argv + ['12'])[2])
signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
START = {'c': [D + '/st', '-i'], 'n': pair.ours(D + '/term') + ['-i']}
W = 'WINDOW'
at = lambda x, y: ['mousemove', '--window', W, x, y]
CASES = {       # each is one call of xdotool: all of it at once
    'drag': at(200, 200) + ['mousedown', 1] + at(300, 250) + at(420, 300) + ['mouseup', 1],
    'two clicks': at(100, 100) + ['click', 1] + at(500, 400) + ['click', 1],
    'click and away': at(160, 160) + ['click', 1] + at(700, 500),
    'wheel then away': at(160, 160) + ['click', 4, 'click', 4, 'click', 5] + at(700, 500),
    'keys and clicks': ['key', '--delay', 0, 'a', 'b'] + at(240, 160) + ['click', 1, 'key', '--delay', 0, 'c'] + at(400, 300) + ['click', 3, 'key', '--delay', 0, 'd', 'Return'],
    'click with ctrl': at(200, 100) + ['keydown', 'ctrl', 'click', 1, 'keyup', 'ctrl', 'click', 1],
    'typed, not on the keyboard': ['type', '--delay', 100, 'line é 日本 👍 ü ñ ß'],       # xdotool gives a key a new meaning for each
    'typed fast': ['type', '--delay', 0, 'The quick brown fox, jumps OVER (13) lazy dogs!'],
}
only = sys.argv[3] if len(sys.argv) > 3 else ''
CASES = {k: v for k, v in CASES.items() if only in k}
got = {}
nest = 'fast%d' % os.getpid()
for w in 'cn':
    try:
        t = pair.Term(w, START[w], pair.desktop(nest + w), (964, 804), D + '/home' + w, ['play'])
        t.start()
        for mode in ('\x1b[?1002h\x1b[?1006h', '\x1b[?1000h\x1b[?1006h'):
            for name, words in CASES.items():
                t.ask(b'\x1bc' + mode.encode())
                for k in range(runs):
                    t.x('mousemove', '--window', t.win, 5, 5)
                    t.read(0.03)
                    stop = k % 2 and 'not on' not in name      # X asks for the keys' meaning when it is read: too late then, in the C as well
                    if stop:
                        os.killpg(t.p.pid, signal.SIGSTOP)
                    t.x(*[t.win if a == W else a for a in words])
                    if stop:
                        time.sleep(0.05)
                        os.killpg(t.p.pid, signal.SIGCONT)
                    r = t.read(0.15, 1.5)
                    if '1002' in mode:          # how many places between are told is a matter of speed
                        r = re.sub(rb'(\x1b\[<32;\d+;\d+M)+(?=\x1b\[<32;)', b'', r)
                    got.setdefault((mode[4:7], name), {}).setdefault(w, {}).setdefault(r, 0)
                    got[mode[4:7], name][w][r] += 1
        t.stop()
    finally:
        pair.no_desktop(nest + w)
bad = 0
for k, v in got.items():
    most = lambda w: max(v[w], key=v[w].get)
    if most('n') != most('c') if 'not on' in k[1] else set(v['n']) - set(v['c']):       # (some of those are lost in both now and then)
        bad += 1
        print(*k, *(f'\n    {w}: ' + '\n       '.join(f'{n} x {b!r}' for b, n in sorted(v[w].items(), key=lambda x: -x[1])[:4]) for w in 'cn'))
print(f'fast input: {len(got) - bad} of {len(got)} cases the same')
sys.exit(bad > 0)
