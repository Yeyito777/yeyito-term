# run.py c|cb DIR CBANG [ST]: glides in a window of the Mac's, on workspace cbtest.
# The C st, or this one, gets the same wheel turns and page keys; DIR gets the
# frame logs and `cpu`, the processor time each part took.
import sys, os, subprocess as sp, time, ctypes, json
kind, D, cbang = sys.argv[1:4]
st = sys.argv[4] if len(sys.argv) > 4 else os.path.expanduser('~/Applications/st.app/Contents/MacOS/st')
here = os.path.dirname(os.path.abspath(__file__)); term = os.path.dirname(os.path.dirname(os.path.dirname(here)))
os.makedirs(D, exist_ok=True); sp.run(f'rm -f {D}/{kind}.*', shell=True)
os.environ['PATH'] = '/opt/homebrew/bin:' + os.environ['PATH']; os.environ['SDL_AUDIODRIVER'] = 'dummy'
T = []; parts = {}; t = 500
def part(name, n, every, what):
    global t
    parts[name] = (t, t + n * every + 150)
    for i in range(n): T.append((t, what)); t += every
    t += 700
if os.environ.get('STARTS'):       # beginnings of glides: each notch and page alone
    for k in range(5): part(f'notches up {k}', 5, 250, 'up'); t -= 700; part(f'notches down {k}', 5, 250, 'down'); t -= 700; part(f'pages up {k}', 5, 250, 'pgup'); t -= 700; part(f'pages down {k}', 5, 250, 'pgdn'); t -= 700
elif os.environ.get('SWIPES'):     # a trackpad's: fingers 120 times a second, then the system's momentum. Gentle ones first: an event moves less than half a line, 14 points high or more
    def swipe(name, most, way):
        global t
        a = t; u = 0
        def e(points, phase, momentum):
            global t
            T.append((round(t, 3), f'pad {way * points} {phase} {momentum}')); t += 1000 / 120
        for i in range(24): e(max(1, round(most * min(1, (i + 1) / 12))), 1 if i == 0 else 2, 0)
        e(0, 4, 0); v = most * .97; first = 1
        while v >= .6: e(max(1, round(v)), 0, first); first = 2; v *= .96
        e(0, 0, 3); parts[name] = (a, t); t += 350
    for k, most in enumerate((6, 5, 6, 40, 90)): swipe(f'{most} points up {k}', most, 1); swipe(f'{most} points down {k}', most, -1)
else:
    part('wheel up', 45, 80, 'up'); part('wheel down', 45, 80, 'down')
    part('pages up', 12, 250, 'pgup'); part('pages down', 12, 250, 'pgdn')
still = 300 if os.environ.get('SWIPES') else 1500; parts['still'] = (t, t + still); t += still
F = f'{D}/{kind}.drive'; open(F, 'w').write(''.join(f'{a} {b}\n' for a, b in T))
if kind == 'c':
    run = f'exec env DYLD_INSERT_LIBRARIES={D}/drive.dylib DRIVE={F} ST_SMOOTHSCROLL_LOG={D}/c.log ST_FRAME_LOG={D}/c.frames {st} -T scroll-c -g 120x40 -e python3 {here}/screen.py {D}/c.ready'
else:
    sp.run(f'mkdir -p {term}/data; rm -f {term}/data/smoothscroll.log', shell=True)
    drive = f'DYLD_INSERT_LIBRARIES={D}/drive.dylib DRIVE={F} SDL_AUDIODRIVER=dummy' if os.environ.get('SWIPES') else ''
    run = f'exec env {drive} ST_SMOOTHSCROLL_LOG=1 {cbang} --bare --hidden --many --allow pty,clipboard,files --class st {term} -- -T scroll-cb -g 120x40 -e python3 {here}/screen.py {D}/cb.ready'
before = sp.run('aerospace list-workspaces --focused', shell=True, capture_output=True, text=True).stdout
sp.Popen(['aerospace', 'spawn', '--workspace', 'cbtest', '--', '/bin/sh', '-c', f'echo $$ > {D}/{kind}.pid; {run} > {D}/{kind}.out 2>&1'], start_new_session=True)
for i in range(400):
    if os.path.exists(f'{D}/{kind}.ready'): break
    time.sleep(.1)
else: print('never ready'); print(open(f'{D}/{kind}.out').read()); sys.exit(1)
time.sleep(1.5); pid = int(open(f'{D}/{kind}.pid').read())
lib = ctypes.CDLL('/usr/lib/libproc.dylib')
def cpu():
    b = (ctypes.c_uint64 * 40)(); lib.proc_pid_rusage(pid, 4, b); return (b[2] + b[3]) * 125 / 3 / 1e6, b[31] / 1e6, b[32] / 1e6, b[33] / 1e6      # ms, million instructions and cycles, mJ
marks = sorted({x for p in parts.values() for x in p}); got = {}
todo = sorted([(a, 'act', b) for a, b in T if kind == 'cb' and not os.environ.get('SWIPES')] + [(m, 'cpu', m) for m in marks], key=lambda x: x[0])
me = f'{term}@1'; ps = []
copies = sp.run([cbang, 'status', term], capture_output=True, text=True).stdout if kind == 'cb' else ''
open(F + '.go', 'w'); t0 = time.monotonic()
for a, w, b in todo:
    time.sleep(max(0, t0 + a / 1000 - time.monotonic()))
    if w == 'cpu': got[b] = (cpu(), (time.monotonic() - t0) * 1000)
    elif b in ('up', 'down'): ps.append(sp.Popen([cbang, 'wheel', me, '0', '1' if b == 'up' else '-1'], stdout=sp.DEVNULL))
    else:
        k = 'KEY_PAGEUP' if b == 'pgup' else 'KEY_PAGEDOWN'
        ps.append(sp.Popen(f'{cbang} key {me} KEY_LSHIFT 1; {cbang} key {me} {k} 1; {cbang} key {me} {k} 0; {cbang} key {me} KEY_LSHIFT 0', shell=True, stdout=sp.DEVNULL))
for p in ps: p.wait()
out = {n: dict(**{w: got[b][0][i] - got[a][0][i] for i, w in enumerate(('cpu_ms', 'minstr', 'mcycles', 'mj'))}, wall_ms=got[b][1] - got[a][1], a=a, b=b) for n, (a, b) in parts.items()}
json.dump(out, open(f'{D}/{kind}.cpu', 'w')); print(json.dumps(out)); print(copies)
if kind == 'cb':
    for c in ('perf', 'gpu'):
        q = sp.run([cbang, c, me], capture_output=True, text=True).stdout; print(q)
        if 'GPU: 0 frames' in q: print('NOTHING WAS SHOWN: these numbers mean little')
    sp.run([cbang, 'type', me, 'x']); time.sleep(.3); sp.run(f'cp {term}/data/smoothscroll.log {D}/cb.log', shell=True)
print(sp.run("aerospace list-windows --monitor all --format '%{window-id} %{workspace} %{window-title}' | grep scroll-", shell=True, capture_output=True, text=True).stdout)
after = sp.run('aerospace list-workspaces --focused', shell=True, capture_output=True, text=True).stdout
print('focused workspace', before.strip(), '->', after.strip())
sp.run([cbang, 'quit', me], stdout=sp.DEVNULL) if kind == 'cb' else os.kill(pid, 15)
time.sleep(.5)
try: os.kill(pid, 9)
except ProcessLookupError: pass
