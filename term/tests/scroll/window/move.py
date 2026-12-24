# what moves: a region a line at a time, fast and in bursts; the wheel and pages; an app with mode 2032
import sys, time, os
k, D = sys.argv[1:3]; ph=open(f'{D}/phase_{k}','w')
def out(s):
    b=s.encode()
    while b: b=b[os.write(1,b):]
def mark(n): ph.write(f'{time.monotonic()*1e3:.3f} {n}\n'); ph.flush()
def row(n): return f'\x1b[48;2;{n%120*2+10};{n//120*20};200m      \x1b[0m row {n} the quick brown fox \x1b[1mbold\x1b[0m \x1b[4munderline\x1b[0m'
R=os.get_terminal_size().lines
def rest(t): time.sleep(t)
open(f'{D}/step_ready_{k}','w')
while not os.path.exists(D+'/go'): time.sleep(.02)
R=os.get_terminal_size().lines
out('\x1b[?25l\x1b[2J\x1b[H'+'\r\n'.join(row(n) for n in range(R+60))); B=R-4; n=60+B; reg=lambda s: out(f'\x1b[3;{B}r\x1b[{B};1H'+s+'\x1b[r')
rest(.5); mark('decsclm one line at a time'); out('\x1b[?4h')
for i in range(8): reg('\n\r'+row(n)); n+=1; rest(.2)
rest(.4); mark('decsclm lines every 40 ms')
for i in range(35): reg('\n\r'+row(n)); n+=1; rest(.04)
rest(.6); mark('decsclm bursts of 6')
for i in range(3):
    reg(''.join('\n\r'+row(n+j) for j in range(6))); n+=6; rest(.5)
mark('a flood beside a glide')
flood=''.join(f'\x1b[{R-1};{1+i%60}H\x1b[3{i%8}m{i:9}' for i in range(12000))+'\x1b[m'
for i in range(20): reg('\n\r'+row(n)); n+=1; out(flood); rest(.03)
rest(.4)
out('\x1b[?4l'); mark('wheel and pages'); 
rest(10)
out('\x1b[?1049h\x1b[?2032h\x1b]2032;c\x07\x1b[2J\x1b[H'+'\r\n'.join(row(j) for j in range(R)))
rest(.5); mark('app mode'); out(f'\x1b]2032;r;1,1,{R},100\x07')
import math
total=0; a=time.monotonic(); i=0
while (t:=time.monotonic()-a)<4:
    p=30*(1-math.cos(t*math.pi/4))   # 60 rows in 4 s, ease in and out
    s=''
    want=math.ceil(p)
    if want>total: s=f'\x1b[{want-total}S'+''.join(f'\x1b[{R-want+j+1};1H'+row(R+j) for j in range(total,want)); total=want
    out('\x1b[?2026h'+s+f'\x1b]2032;o;{round((total-p)*1000)}\x07\x1b[?2026l')
    i+=1; time.sleep(max(0,a+i*.00606-time.monotonic()))
out('\x1b]2032;o;0\x07'); mark('end'); rest(.3); out('.'); rest(.5)       # the log is written at the first still frame
