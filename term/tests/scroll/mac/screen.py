# fills the scrollback, says so with a file, and waits
import os, sys, time
n = 0
for n in range(3000): sys.stdout.write(f'\x1b[3{n%8}mrow {n}\x1b[0m the quick brown fox \x1b[1mbold\x1b[0m \x1b[4munderline\x1b[0m \x1b[48;5;{17+n%200}m a background \x1b[0m {"jumps over the lazy dog " * 3}\r\n')
sys.stdout.flush(); open(sys.argv[1], 'w'); time.sleep(40)
