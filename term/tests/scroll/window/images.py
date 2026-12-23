# the steps with images, shown by still.py after its own
import sys, time, base64, zlib
w = lambda s: (sys.stdout.write(s), sys.stdout.flush())
W,H=240,160
def send(i, seed):
    px=bytes(v for y in range(H) for x in range(W) for v in ((x*255//W), (y*255//H), 255 if ((x//20+y//20+seed)%2) else 40))
    d=base64.b64encode(zlib.compress(px)).decode(); c=[d[k:k+4000] for k in range(0,len(d),4000)]
    for k,p in enumerate(c): w('\x1b_G'+(f'a=t,q=2,f=24,o=z,i={i},s={W},v={H},' if k==0 else '')+f'm={int(k<len(c)-1)};{p}\x1b\\')
def fill():
    w('\x1b_Ga=d,d=a,q=2\x1b\\\x1b[?1049h\x1b[?25l\x1b[?2032h\x1b]2032;c\x07\x1b[r\x1b[H\x1b[2J')
    for y in range(30): w(f'\x1b[{y+1};1H\x1b[44;97m side {y:2} \x1b[0m\x1b[{y+1};11Hrow {y:2} some text that goes under and beside a picture \x1b[4munderlined\x1b[0m')
def put(i,row,col,extra=''): w(f'\x1b[{row};{col}H\x1b_Ga=p,q=2,i={i},p={row},C=1{extra}\x1b\\')
R='\x1b]2032;r;1,11,25,100\x07'; up='\x1b[1;25r\x1b[%dS\x1b[r'; dn='\x1b[1;25r\x1b[%dT\x1b[r'; o='\x1b]2032;o;%d\x07'
K='\x1b]2032;k;1,11,25,100\x07'
def base(k=''): fill(); w(k); put(1,3,20); put(2,16,40); put(1,20,70,',z=-1')
steps=[
 lambda:(send(1,0),send(2,1),base()),
 lambda:(base(),w(R+up%2+o%1500)),
 lambda:w(o%333),
 lambda:(base(K),w(R+up%4+o%1870)),
 lambda:(base(K),w(R+dn%3+o%-1250)),
 lambda:w(o%-2700),
 lambda:(base('\x1b]2032;k;5,11,18,60;1,61,25,100\x07'),w(R+up%1+o%600)),
 lambda:(base('\x1b]2032;k;5,11,18,60\x07'),w(R+dn%2+o%-900)),
 lambda:w(o%0),
]
