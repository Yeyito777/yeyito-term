# four seconds of region glides over a scrollback of coloured rows, then nothing
import os, sys, time
out = lambda s: os.write(1, s.encode())
row = lambda n: f'\x1b[48;2;{n%120*2+10};{n//120%6*20};200m      \x1b[0m row {n} the quick brown fox \x1b[1mbold\x1b[0m'
R = os.get_terminal_size().lines; n = R + 150
out('\x1b[?25l' + '\r\n'.join(row(i) for i in range(n)) + '\x1b[?4h'); open(sys.argv[1], 'w')
for i in range(40): out(f'\x1b[3;{R-3}r\x1b[{R-3};1H' + ''.join('\n\r' + row(n + j) for j in range(1 + i % 3)) + '\x1b[r'); n += 1 + i % 3; time.sleep(.1)
out('\x1b[?4l'); time.sleep(21600)
