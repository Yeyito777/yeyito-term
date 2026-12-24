# one still picture for each step written to the file named
import sys, time, os
w = lambda s: (sys.stdout.write(s), sys.stdout.flush())
C, R = 100, 30
def fill():
    w('\x1b[?1049h\x1b[?25l\x1b[?2032h\x1b]2032;c\x07\x1b[r\x1b[H\x1b[2J')
    for y in range(R):
        w(f'\x1b[{y+1};1H\x1b[44;97m side {y:2} \x1b[0m\x1b[{y+1};11H\x1b[3{y%8}m{"│" if y%2 else "├"} row {y:2}\x1b[0m \x1b[1mbold\x1b[0m \x1b[4munderline\x1b[0m gjpqy|█▀▄ \x1b[48;5;{17+y}m a background \x1b[0m \x1b[7mreverse\x1b[0m')
def card():
    for y in range(3, 9): w(f'\x1b[{y+1};60H\x1b[45m panel {y}           \x1b[0m')
steps = [
 lambda: fill(),
 lambda: (fill(), w('\x1b]2032;r;1,11,25,100\x07\x1b[1;25r\x1b[2S\x1b[r\x1b]2032;o;1500\x07')),
 lambda: w('\x1b]2032;o;333\x07'),
 lambda: w('\x1b]2032;o;1870\x07'),
 lambda: (fill(), w('\x1b]2032;r;1,11,25,100\x07\x1b[1;25r\x1b[3T\x1b[r\x1b]2032;o;-500\x07')),
 lambda: w('\x1b]2032;o;-2250\x07'),
 lambda: (fill(), card(), w('\x1b]2032;r;1,11,25,59;10,60,25,79;1,80,25,100\x07\x1b[1;25r\x1b[2S\x1b[r'), card(), w('\x1b]2032;o;1250\x07')),
 lambda: (fill(), card(), w('\x1b]2032;r;1,11,25,59;10,60,25,79;1,80,25,100\x07\x1b[1;25r\x1b[2T\x1b[r'), card(), w('\x1b]2032;o;-700\x07')),
 lambda: w('\x1b]2032;o;0\x07'),
]
import images
steps += images.steps
open(sys.argv[1] + '_ready_' + sys.argv[2], 'w')
seen = -1
while True:
    try: s = int(open(sys.argv[1]).read())
    except Exception: s = -1
    if s == 99: break
    if s != seen: seen = s; steps[s](); open(sys.argv[1] + '_done_' + sys.argv[2], 'w').write(f'{s}\n')
    time.sleep(.02)
