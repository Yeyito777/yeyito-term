# Random video commands and passing time for the players' test: OUT COUNT SEED CLIPDIR
# Real streams, made once by ffmpeg in CLIPDIR.
import base64, os, random, struct, subprocess, sys
out, count, seed, clips = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
rng = random.Random(seed)
FF = ['ffmpeg', '-v', 'error', '-y', '-threads', '1']

def packets(path, kind):
    r = subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'packet=pts_time,size,flags', '-of', 'csv=p=0', path], capture_output=True, text=True, check=True)
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', path, '-c', 'copy', '-f', 'data', '-map', '0:0', '-'], capture_output=True, check=True).stdout
    at, all = 0, []
    for l in r.stdout.split():
        t, size, flags = l.split(',')[:3]
        all.append((round(float(t) * 1e6), 'K' in flags, raw[at:at + int(size)])); at += int(size)
    assert at == len(raw), (path, at, len(raw))
    return all

def clip(name, *args):
    path = os.path.join(clips, name + '.nut')
    if not os.path.exists(path):
        own = '%s.%d.nut' % (path, os.getpid())         # another run may be making it too
        subprocess.run(FF + list(args) + [own], check=True); os.rename(own, path)
    return packets(path, name[0])

def video(name, w, h, fps, gop, bf, secs=6):
    return clip(name, '-f', 'lavfi', '-i', 'testsrc=size=%dx%d:rate=%s:duration=%d' % (w, h, fps, secs), '-c:v', 'libx264', '-preset', 'veryfast', '-pix_fmt', 'yuv420p',
                '-g', str(gop), '-bf', str(bf), '-x264-params', 'repeat-headers=1:scenecut=0:open-gop=0', '-bsf:v', 'dump_extra=freq=keyframe')
def audio(name, rate, ch, tone, secs=6):
    return clip(name, '-f', 'lavfi', '-i', 'sine=frequency=%d:sample_rate=%d:duration=%d' % (tone, rate, secs), '-ac', str(ch), '-c:a', 'aac', '-b:a', '64k')
os.makedirs(clips, exist_ok=True)
V = [(64, 48, 30, video('v1', 64, 48, 30, 15, 0)), (160, 90, 25, video('v2', 160, 90, 25, 50, 2)), (96, 64, 60, video('v3', 96, 64, 60, 30, 3, 4))]
A = [(48000, 2, audio('a330', 48000, 2, 330)), (44100, 2, audio('a440', 44100, 2, 440)), (22050, 1, audio('a550', 22050, 1, 550))]

f = open(out, 'wb')
# D: a packet, more may follow at once. Before anything else the decoders come to rest.
def apc(body, kind=b'A'): f.write(kind + struct.pack('<i', len(body)) + body)
def wait(us): f.write(b'W' + struct.pack('<i', us))
def cmd(i, k, payload=b'', q=None, extra=''):
    if isinstance(payload, str): payload = payload.encode()
    s = 'Ga=v,i=%s,k=%s%s%s' % (i, k, ',q=%d' % q if q is not None else '', extra)
    b = base64.b64encode(payload)
    if rng.random() < .3: b = b.rstrip(b'=')
    if len(b) > 8 and rng.random() < .1:            # in pieces
        cut = rng.randrange(1, len(b) // 4) * 4 if len(b) >= 8 else 4
        apc((s + ',m=1;').encode() + b[:cut], b'D' if k == 'd' else b'A'); apc(b'Gm=0;' + b[cut:], b'D' if k == 'd' else b'A')
    else: apc(s.encode() + (b';' + b if b or rng.random() < .5 else b''), b'D' if k == 'd' else b'A')
seq = 0
def ask(i):
    global seq
    seq += 1
    cmd(i, 'q', rng.choice(['seq=%d' % seq] * 8 + ['', 'x seq=1', 'a=1 seq=-5 ', 'seq=99999999999999999999', 'seq=9223372036854775807']))

open_ = {}          # what the generator thinks is open
class Player: pass
def bad_config():
    keys = {'video': 'h264', 'width': '64', 'height': '48', 'audio': 'aac', 'rate': '48000', 'channels': '2', 'pause': '1', 'volume': '.5', 'prebuffer': '100', 'config': '1190', 'other': 'x'}
    for k in rng.sample(list(keys), rng.randrange(0, 4)): keys.pop(k)
    for k in rng.sample(list(keys), min(len(keys), rng.randrange(0, 3))): keys[k] = rng.choice(['', '0', '-1', '5000', '1.5', '1.', '.', '4096', 'h265', '1x', '99999999999999999999', 'zz', '119', '12' * 65, '11' * 64, '1' * 17])
    l = ['%s=%s' % x for x in keys.items()]
    rng.shuffle(l)
    if rng.random() < .1: l.append(rng.choice(['x', '=1', 'width']))
    return rng.choice([' ', '\n', '\t ', '  ']).join(l) + ' ' * rng.choice([0, 0, 0, 1, 1000])
def open_one(i):
    p = Player(); has = rng.choice(['v', 'v', 'a', 'va', 'va'])
    p.v = rng.choice(V) if 'v' in has else None; p.a = rng.choice(A) if 'a' in has else None
    t = []
    if p.v: t += ['video=h264', 'width=%d' % p.v[0], 'height=%d' % p.v[1]]
    if p.a: t += ['audio=aac', 'rate=%d' % p.a[0], 'channels=%d' % p.a[1]]
    if p.a and rng.random() < .3: t.append('live=1')     # nothing to a video with sound, and unknown to the C
    p.pre = rng.choice([0, 100, 200, 300, 500, None])
    if p.pre is not None: t.append('prebuffer=%d' % p.pre)
    p.paused = rng.random() < .2
    if p.paused: t.append('pause=1')
    if rng.random() < .2: t.append('volume=0.%d' % rng.randrange(10))
    p.vi = p.ai = 0; p.late = rng.choice([0, 0, 0, 500000]); p.ended = False
    if i in open_ or len(open_) < 16: open_[i] = p
    cmd(i, 'o', ' '.join(t), rng.choice([None, 1, 2]))
def feed(i, until):
    p = open_[i]
    while not p.ended:
        v = p.v[3][p.vi] if p.v and p.vi < len(p.v[3]) else None
        a = p.a[2][p.ai] if p.a and p.ai < len(p.a[2]) else None
        if v and (not a or v[0] <= a[0] + p.late):
            if v[0] > until: break
            p.vi += 1; cmd(i, 'd', struct.pack('>BBq', 0, v[1], v[0]) + v[2])
        elif a:
            if a[0] + p.late > until: break
            p.ai += 1; cmd(i, 'd', struct.pack('>BBq', 1, 0, a[0] + p.late) + a[2])
        else: break
    p.sent = until
IDS = [1, 2, 3, 4, 5, 6]
def big(i, mb): f.write(b'Z' + struct.pack('<ii', i, mb))        # a picture's packet of so many megabytes of nothing
def put(i, stream, l, shift=0):
    for t, key, data in l: cmd(i, 'd', struct.pack('>BBq', stream, key, t + shift) + data)
def edges():
    # the queue is full: the decoder waits with its pictures, paused
    cmd(1, 'o', 'video=h264 width=64 height=48 pause=1 prebuffer=0'); put(1, 0, V[0][3][:60]); wait(1000); ask(1)
    for k in range(6): big(1, 14); ask(1)
    cmd(1, 'f'); ask(1); big(1, 14); ask(1); put(1, 0, V[0][3][:20]); cmd(1, 's', 'pause=0'); wait(100000); ask(1)
    apc(b'Ga=d,d=I,i=1'); ask(1)
    # what is no picture and no sound
    for start in (0, 20):
        cmd(2, 'o', 'video=h264 width=64 height=48 audio=aac rate=48000 channels=2 prebuffer=100')
        put(2, 0, V[0][3][:start]); wait(10000); ask(2)
        for n in (1, 5, 300): cmd(2, 'd', struct.pack('>BBq', 0, 1, 700000) + bytes(rng.randrange(256) for _ in range(n))); wait(1000); ask(2)
        put(2, 0, V[0][3][start:start + 30]); ask(2)
        for n in (1, 7, 300): cmd(2, 'd', struct.pack('>BBq', 1, 0, 0) + b'\xff' * n); wait(1000); ask(2)
        put(2, 1, A[0][2][:40]); wait(100000); ask(2); cmd(2, 'f'); ask(2); put(2, 1, A[0][2][:4]); ask(2)
    # a picture cut short
    cmd(2, 'f'); t, key, data = V[1][3][0]
    cmd(2, 'd', struct.pack('>BBq', 0, 1, t) + data[:len(data) // 2]); put(2, 0, V[1][3][1:12]); wait(100000); ask(2)
    # streams it has not
    cmd(3, 'o', 'video=h264 width=64 height=48'); put(3, 1, A[0][2][:2]); ask(3)
    cmd(3, 'o', 'audio=aac rate=48000 channels=2'); put(3, 0, V[0][3][:2]); ask(3)
    # another size, with pictures that come out of order; and larger than can be, then small again
    cmd(4, 'o', 'video=h264 width=160 height=90 prebuffer=0')
    put(4, 0, V[1][3][:23]); put(4, 0, V[2][3][:33], 920000); put(4, 0, V[0][3][:15], 1530000); cmd(4, 'e')
    for _ in range(26): wait(100000); ask(4)
    cmd(5, 'o', 'video=h264 width=4096 height=4096 prebuffer=0'); put(5, 0, HUGE); wait(100000); ask(5)
    put(5, 0, V[0][3][:15], 200000); wait(100000); ask(5); cmd(5, 'f'); ask(5); put(5, 0, V[0][3][:15]); wait(100000); ask(5)
    # as many as may be open and one more, whose place comes when another is closed or replaced
    for i in range(10, 28): cmd(i, 'o', 'video=h264 width=64 height=48 prebuffer=0')
    for i in (13, 27): cmd(i, 'o', 'video=h264 width=160 height=90 prebuffer=0')
    apc(b'Ga=d,d=I,i=11'); cmd(27, 'o', 'video=h264 width=64 height=48 prebuffer=0')
    for i in range(10, 28): put(i, 0, V[0][3][:4]) if i % 5 == 0 else None
    wait(100000)
    for i in range(10, 28): ask(i)
    # all closed at once
    apc(b'Ga=d,d=A')
    for i in range(1, 7): ask(i)
def sound():
    # a steady tone that others join and leave, each sent a little ahead in uneven parts
    def heard():
        for i in (1, 2, 3): ask(i)
        f.write(b'S')
    T = [(1, 0), (2, 1), (3, 2)]
    for i, a in T: cmd(i, 'o', 'audio=aac rate=%d channels=%d prebuffer=100' % A[a][:2])
    at = {1: 0, 2: -400000, 3: -900000}; n = {1: 0, 2: 0, 3: 0}; now = 0
    while now < 3500000:
        for i, a in T:
            ahead = rng.choice([130000, 160000, 300000])
            while n[i] < len(A[a][2]) and A[a][2][n[i]][0] < now + at[i] + ahead and now + at[i] >= -100000:
                t, key, data = A[a][2][n[i]]; n[i] += 1; cmd(i, 'd', struct.pack('>BBq', 1, 0, t) + data)
        wait(16667); now += 16667
        if now // 500000 != (now - 16667) // 500000: heard()
def live():
    # OUT.want: what each question is to be answered. The C has no such option.
    want = open(out + '.want', 'w'); l = V[0][3]; other = video('v4', 96, 64, 30, 15, 0); n = 0
    def give(l, shift=0): nonlocal n; put(1, 0, l, shift); n += len(l)
    # shown and dropped are together one for each picture sent, though nothing is placed anywhere
    def see(state, us): cmd(1, 'q', 'seq=1'); want.write('state=%s pos=%d count=%d live=1\n' % (state, us, n))
    def picture(w, h, us): f.write(b'P'); want.write('picture there %d %d %d\n' % (w, h, us))
    at = lambda k: l[k][0]
    cmd(1, 'o', 'video=h264 width=64 height=48 prebuffer=5000 live=1'); see('buffering', -1)
    for k in range(12): give(l[k:k + 1]); see('playing', at(k)); wait(33333)        # each at once
    wait(3000000); see('playing', at(11))                                           # nothing comes for a while
    give(l[12:14]); see('playing', at(13)); give(l[14:60]); see('playing', at(59))  # then much of it
    # paused: the picture stays, and what waits is not counted yet
    cmd(1, 's', 'pause=1'); put(1, 0, l[60:64]); see('paused', at(59)); wait(100000); see('paused', at(59))
    n += 4; cmd(1, 's', 'pause=0'); see('playing', at(63))
    # a flush keeps the picture until the next one, here from an earlier time
    cmd(1, 'f'); see('buffering', -1); picture(64, 48, at(63)); wait(200000); picture(64, 48, at(63))
    give(l[30:33]); see('playing', at(32)); picture(64, 48, at(32))
    # another size, from a picture that needs no other, and back
    give(other[:3], 2000000); see('playing', other[2][0] + 2000000); picture(96, 64, other[2][0] + 2000000)
    give(l[45:47], 2000000); see('playing', at(46) + 2000000); picture(64, 48, at(46) + 2000000)
    cmd(1, 'e'); see('ended', at(46) + 2000000)
    n = 0; cmd(1, 'o', 'video=h264 width=64 height=48 live=1 pause=1'); put(1, 0, l[:3]); n = 1; see('paused', at(0)); n = 3; cmd(1, 's', 'pause=0'); see('playing', at(2))
if len(sys.argv) > 5 and sys.argv[5] == 'live': live(); f.write(b'.'); sys.exit()
if len(sys.argv) > 5 and sys.argv[5] == 'sound': sound(); f.write(b'.'); sys.exit()
if len(sys.argv) > 5:
    HUGE = video('vhuge', 4160, 4112, 10, 1, 0, 1)[:2]
    apc(b'Ga=v,i=31,k=c'); edges(); f.write(b'.'); sys.exit()
apc(b'Ga=v,i=31,k=c')
for step in range(count):
    r = rng.random()
    i = rng.choice(list(open_) or IDS) if rng.random() < .9 else rng.choice(IDS)
    p = open_.get(i)
    if r < .06 or not open_: open_one(i if rng.random() < .3 else rng.choice(IDS))
    elif r < .10: cmd(rng.choice([7, 8]), 'o', bad_config()); apc(b'Ga=d,d=I,i=7'); apc(b'Ga=d,d=I,i=8')
    elif r < .13: apc(rng.choice([b'Ga=d,d=I,i=%d', b'Ga=d,d=i,i=%d']) % i) if p is None else (apc(b'Ga=d,d=I,i=%d' % i), open_.pop(i))
    elif r < .16: cmd(i, rng.choice('zdx'), rng.choice([b'', b'\0' * 10, b'\0' * 9, b'\2' + b'\0' * 12, b'\0\2' + b'\0' * 12, b'\0\1\x7f' + b'\0' * 20]))
    elif r < .19: apc(b'Ga=p,i=%d,p=1,c=8,r=4,C=1' % i)
    elif r < .23 and p:                                                     # seek
        t = rng.randrange(0, 5000000)
        cmd(i, 'f', rng.choice(['start=%d' % t, 'start=%d' % t, '', 'start=x']), rng.choice([None, 2]))
        p.vi = p.ai = 0; p.ended = False; p.sent = t
        if p.v:
            while p.vi + 1 < len(p.v[3]) and p.v[3][p.vi + 1][0] <= t: p.vi += 1
            while p.vi and not p.v[3][p.vi][1]: p.vi -= 1
        if p.a:
            t2 = p.v[3][p.vi][0] if p.v else t
            while p.ai + 1 < len(p.a[2]) and p.a[2][p.ai][0] + p.late < t2: p.ai += 1
    elif r < .28: cmd(i, 's', rng.choice(['pause=1', 'pause=0', 'pause=0', 'volume=0', 'volume=.7 pause=0', 'volume=1', 'pause=2', 'volume=1.1', 'pause', '']))
    elif r < .30 and p: p.ended = True; cmd(i, 'e')
    elif r < .60:
        for j, p in list(open_.items()):
            if rng.random() < .8: feed(j, getattr(p, 'sent', 0) + rng.choice([100000, 300000, 600000]))
    elif r < .63:                                                           # the display's refreshes
        period = rng.choice([0, 16667, 8333, 6944, 3000, 33333]); f.write(b'R' + struct.pack('<ii', period, rng.randrange(-period, period + 1)))
    else: wait(rng.choice([1013, 16789, 33457, 33211, 50123, 100211, 150307]))   # less than the sound given ahead
    for j in list(open_): ask(j)
    if rng.random() < .1: ask(i)
f.write(b'.')
