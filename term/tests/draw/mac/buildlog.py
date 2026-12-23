"""A build's output, as long as argv[1] seconds: colours, a progress bar, warnings, wide and odd characters."""
import random, sys, time
r = random.Random(7); n = int(float(sys.argv[1]) * 25)
for i in range(n):
    p = i * 40 // n
    k = r.random()
    if k < .12: print('\x1b[1msrc/part%d.c:%d:%d: \x1b[35mwarning: \x1b[0m\x1b[1munused variable ‘x%d’\x1b[0m [\x1b[1;35m-Wunused\x1b[0m]' % (i % 9, r.randrange(900), r.randrange(80), i))
    elif k < .16: print('\x1b[1;31merror:\x1b[0m \x1b[38;2;%d;%d;200mtry again\x1b[0m 日本語 \U0001f680 ✓ \x1b[4mdocs\x1b[0m \x1b[9mold\x1b[0m \x1b[7m inverse \x1b[0m' % (r.randrange(256), r.randrange(256)))
    else: print('\x1b[32m  CC\x1b[0m  build/%s.o %s' % (''.join(r.choice('abcdefgh_') for _ in range(12)), '\x1b[2m-O2 -Wall' + ' -Iinclude' * r.randrange(1, 12) + '\x1b[0m'))
    print('\r\x1b[K[\x1b[48;5;%dm%s\x1b[0m%s] %d%%' % (22 + p, ' ' * p, '░' * (40 - p), i * 100 // n), end='\r', flush=True)
    time.sleep(.04)
print('\x1b[K\x1b[1;32mdone\x1b[0m')
