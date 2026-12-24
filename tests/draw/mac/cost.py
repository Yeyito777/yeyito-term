#!/usr/bin/env python3
"""What the same stretch of ordinary use costs the C st and ours, start-up left out:
  cost.py DIR ST CBANG TERM_DIR [-p] REC:FROM:TO...
Both windows play it at once on workspace cbtest. Per stretch: processor time,
instructions, cycles, energy and wake-ups of each process, from the kernel. With
-p `sample` looks into ours too and both get a memory map (that costs time itself:
leave the numbers aside)."""
import ctypes, os, subprocess as sp, sys, time
d, st, cb, term = map(os.path.abspath, sys.argv[1:5]); a = sys.argv[5:]; prof = '-p' in a
if prof: a.remove('-p')
here = os.path.dirname(os.path.abspath(__file__)); recs = [os.path.abspath(x.rsplit(':', 2)[0]) + ':' + ':'.join(x.rsplit(':', 2)[1:]) for x in a]
sp.run(['rm', '-rf', d]); os.makedirs(d)
os.environ.update(PATH='/opt/homebrew/bin:' + os.environ['PATH'], SDL_AUDIODRIVER='dummy', CBANG_TEST_PASTEBOARD='stdrawtest')
play = '-g 100x32 -e python3 %s/stretch.py %s %%s %s' % (here, d, ' '.join(recs))
run = {'c': '%s -T stdraw-c %s' % (st, play % 'c'), 'n': '%s --bare --many --hidden --allow pty,clipboard,files --class st %s -- -T stdraw-n %s' % (cb, term, play % 'n')}
for n, c in run.items():
    sp.Popen(['aerospace', 'spawn', '--workspace', 'cbtest', '--', '/bin/sh', '-c', 'echo $$ > %s/%s.pid; exec %s > %s/%s.log 2>&1' % (d, n, c, d, n)], stdout=sp.DEVNULL)
lib = ctypes.CDLL('/usr/lib/libproc.dylib')
def use(pid):
    b = (ctypes.c_uint64 * 40)(); lib.proc_pid_rusage(pid, 4, b)
    return (b[2] + b[3]) * 125 / 3 / 1e6, b[31] / 1e6, b[32] / 1e6, b[33] / 1e6, b[4] + b[5]
def wait(m):
    end = time.time() + 15
    while not all(os.path.exists('%s/%s.%s' % (d, n, m)) for n in run):
        if time.time() > end: sys.exit('no ' + m)
        time.sleep(.003)
try:
    for k in range(len(recs)):
        wait('a%d' % k); time.sleep(.3); pid = {n: int(open('%s/%s.pid' % (d, n)).read()) for n in run}
        s = {n: use(p) for n, p in pid.items()}; open('%s/go.a%d' % (d, k), 'w'); t = time.time()
        if prof: sp.Popen(['sample', str(pid['n']), '6', '1', '-mayDie', '-file', '%s/sample.%d' % (d, k)], stdout=sp.DEVNULL, stderr=sp.DEVNULL)
        wait_end = 'b%d' % k
        while not all(os.path.exists('%s/%s.%s' % (d, n, wait_end)) for n in run): time.sleep(.01)
        time.sleep(.2); e = {n: use(p) for n, p in pid.items()}; print(os.path.basename(recs[k]), '%.1f s' % (time.time() - t))
        for n in run: print('  ', {'c': 'C   ', 'n': 'ours'}[n], '%7.1f ms  %8.1f Minstr  %8.1f Mcycles  %7.1f mJ  %5d wakes' % tuple(y - x for x, y in zip(s[n], e[n])))
        r = [(e['n'][i] - s['n'][i]) / max(1e-9, e['c'][i] - s['c'][i]) for i in range(3)]; print('   ours / C  %.2f time  %.2f instructions  %.2f cycles' % tuple(r), flush=True)
        if prof and k == len(recs) - 1:
            for p in [sp.Popen('footprint %d > %s/%s.footprint; vmmap -summary %d > %s/%s.vmmap 2>&1; vmmap %d > %s/%s.regions 2>&1' % ((pid[n], d, n) * 3), shell=True) for n in run]: p.wait()
        if k == len(recs) - 1: sp.run([cb, 'perf', term]); sp.run([cb, 'gpu', term])
        open('%s/go.b%d' % (d, k), 'w')
finally:
    for n in run:
        try: os.kill(int(open('%s/%s.pid' % (d, n)).read()), 15)
        except (OSError, ValueError): pass
