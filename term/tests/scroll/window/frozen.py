# frozen.py DIR FIRST LAST: does the window go on showing what st draws? Each run
# is a new st in a nested desktop with region glides, then wheel turns; every
# turn must change the picture. At the first that does not, for two seconds and
# five turns, st is left as it is and what can be known about it is in DIR/found.
import os, subprocess as sp, sys, time
D, first, last = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
here = os.path.dirname(os.path.abspath(__file__)); term = os.path.abspath(here + '/../../..')
cbang = os.environ.get('CBANG', os.path.expanduser('~/Workspace/active-development/cbang/cbang'))
os.makedirs(D, exist_ok=True)
sh = lambda c, **k: sp.run(c, shell=True, capture_output=True, text=True, **k)
assert sh(f'cc -O2 -o {D}/grab {here}/grab.c -lX11').returncode == 0
def desk(n):
    sh(f'dwm start {n}'); d = sh(f'dwm -e {n} display').stdout.strip().split()
    d = next((x for x in d if x.startswith(':')), ''); return d if sh(f'DISPLAY={d} xdotool getdisplaygeometry').returncode == 0 else ''
def whose(): q = sh(f"pgrep -f '^{cbang} --many .*{D}/[r]eady'").stdout.split(); return int(q[0]) if q else 0
def end():
    if whose(): os.kill(whose(), 15)
def changes(f, since): return [l for l in open(f) if l.count(' ') == 4 and float(l.split()[0]) >= since]
for run in range(first, last + 1):
    n = f'frozen{run}'; d = desk(n)
    if not d: print(run, 'no desktop', flush=True); sh(f'dwm stop {n}'); time.sleep(5); continue
    for f in ('ready', 'col'): sh(f'rm -f {D}/{f}')
    cmd = f'exec env ST_SMOOTHSCROLL_LOG=1 {cbang} --many --allow pty,clipboard,files --class St {term} -- -g 180x48 -e python3 -B {here}/glides.py {D}/ready'
    p = sp.Popen(['systemd-run', '--user', '--quiet', '--collect', *([f'--setenv=LD_PRELOAD={os.environ["PRELOAD"]}'] if 'PRELOAD' in os.environ else []), f'--unit=st-{n}-{os.getpid()}', '--nice=5', f'--setenv=DISPLAY={d}', f'--setenv=PATH={os.environ["PATH"]}', 'sh', '-c', f'{cmd} > {D}/out 2>&1'])      # lives on when this script ends
    for i in range(1200):
        if os.path.exists(f'{D}/ready'): break
        time.sleep(.1)
    else: print(run, 'st never came', open(f'{D}/out').read()[-300:], flush=True); sh(f'dwm stop {n}'); continue
    for i in range(100):
        w = sh(f"DISPLAY={d} xdotool search --onlyvisible --class '^(St|st-256color)$'").stdout.split()
        if w: break
        time.sleep(.1)
    else: print(run, 'no window', flush=True); end(); sh(f'dwm stop {n}'); continue
    g = dict(l.split('=') for l in sh(f'DISPLAY={d} xdotool getwindowgeometry --shell {w[0]}').stdout.split())
    x, y = int(g['X']) + 18, int(g['Y']) + 40
    sh(f'DISPLAY={d} xdotool mousemove {x + 300} {y + 200}')
    grab = sp.Popen(f'exec {D}/grab {d} {x} {y} 500 60 25 > {D}/col', shell=True)
    pid = whose(); time.sleep(5.5); seen = len(changes(f'{D}/col', 0)); still = 0; turns = 0; t0 = time.monotonic()
    for k in range(44):         # up and down in turn, in groups like the hand's
        t = time.monotonic() * 1e3
        sh(f'DISPLAY={d} xdotool click --repeat 2 --delay 45 {4 if k // 4 % 2 == 0 else 5}'); time.sleep(.12); turns += 1
        moved = changes(f'{D}/col', t)
        if moved: still = 0; continue
        still += 1
        if still == 1: since = t; notes = []
        q = sh(f'{cbang} gpu {term}').stdout; notes.append(f'turn {turns}, {still} without a change: {q.splitlines()[0]} | {q.splitlines()[1]} | {sh(f"{cbang} dump {term} ss ss_last app_drawing app_inframe").stdout.split()[:60]}')
        if still >= 5 and time.monotonic() * 1e3 - since > 2000: break
    grab.kill()
    if still >= 5:
        copy = sh(f'{cbang} status {term}').stdout
        out = [f'run {run} pid {pid} desktop {n} {d} window {w} still since {since}', *notes, copy]
        me = next((l.split()[0] for l in copy.splitlines() if str(pid) in l), term)
        for c in (f'{cbang} gpu {me}', f'{cbang} perf {me}', f'sleep 1; {cbang} gpu {me}', f'eu-stack -p {pid} | grep -v ^$', f'sleep 1; eu-stack -p {pid} | grep -v ^$', f'grep . /proc/{pid}/task/*/wchan /proc/{pid}/task/*/comm', f'{D}/grab {d} {D}/found.ppm', f'DISPLAY={d} xdotool getmouselocation', f'DISPLAY={d} xdotool click 4; sleep 1; {cbang} gpu {me}; {D}/grab {d} {D}/found2.ppm; cmp {D}/found.ppm {D}/found2.ppm', f'{cbang} wheel {me} 0 1; sleep 1; {cbang} gpu {me}; {D}/grab {d} {D}/found3.ppm; cmp {D}/found2.ppm {D}/found3.ppm', f'cp {term}/data/smoothscroll.log {D}/', 'uptime'):
            try: q = sh(c, timeout=60); out += ['$ ' + c, q.stdout + q.stderr]
            except Exception as e: out += ['$ ' + c, str(e)]
        open(f'{D}/found', 'w').write('\n'.join(out)); print(run, 'FROZEN', out[0], flush=True); sys.exit(3)
    print(run, f'{seen} pictures of the glides, {turns} turns, all shown; {time.monotonic() - t0:.0f} s', flush=True)
    end(); time.sleep(.5); sh(f'dwm stop {n}')
