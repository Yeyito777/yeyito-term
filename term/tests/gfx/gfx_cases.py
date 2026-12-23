"""Random Kitty graphics commands and line movements, for gfx_ref.c and
gfx_test.cbang to do the same.

    python3 gfx_cases.py OUT COUNT SEED [many|big]

An operation is one byte and then numbers of 4 bytes, low first; see OPS in
gfx_ref.c. `many` runs into the limits on how many images and placements there
are, `big` into the one on memory."""
import base64, random, struct, sys, zlib
sys.argv, args = ['png_cases.py', '/dev/null', '0', '0'], sys.argv[1:]
sys.path.insert(0, __file__.rsplit('/', 1)[0])
import png_cases as P

out, count, seed = args[0], int(args[1]), int(args[2])
style = args[3] if len(args) > 3 else ''
rng = random.Random(seed)
ROWS, SLOTS = 12, 60
f = open(out, 'wb')


def op(kind, *numbers, data=None):
    f.write(kind.encode() + struct.pack('<%di' % len(numbers), *numbers))
    if data is not None:
        f.write(struct.pack('<i', len(data)) + data)


free = list(range(1, SLOTS))
line = [free.pop() for _ in range(ROWS)]
other = [free.pop() for _ in range(ROWS)]
hist, scr, alt = [], 0, 0


def state():
    op('T', alt, scr, len(hist), *line, *hist)


def move():
    global line, other, hist, scr, alt
    what = rng.randrange(9)
    if what < 4 and not alt:                    # scroll
        for _ in range(rng.randrange(1, 5)):
            hist.append(line.pop(0))
            if len(hist) > 20:
                gone = hist.pop(0)
                op('R', gone)
                free.insert(0, gone)
            line.append(free.pop())
    elif what == 4:
        a, b = rng.randrange(ROWS), rng.randrange(ROWS)
        line[a], line[b] = line[b], line[a]
    elif what == 5:
        i = rng.randrange(ROWS)
        new = free.pop()
        op('M', line[i], new)
        free.insert(0, line[i])
        line[i] = new
    elif what == 6 and rng.random() < .5:
        op('D', rng.choice(line), rng.choice(free), rng.randrange(0, 5))
    elif what == 7 and rng.random() < .5:
        # a line's cells go to others: LINE, offset, columns, and where the output begins
        op('F', rng.choice(line + hist), rng.randrange(0, 60), rng.randrange(1, 40), rng.randrange(0, 30))
    elif what == 8 and rng.random() < .3:
        if alt:
            op('C', 1)
        line, other, alt = other, line, 1 - alt
    scr = 0 if alt or rng.random() < .5 else rng.randrange(len(hist) + 1)
    state()


full = style != '' and seed % 2 == 1            # nothing but images that stay in view
ids = [0, 1, 2, 3, 4, 5, 6, 7, 4000000000, 4278190081]
sent = 0


def number(rng, good):
    return rng.choice(good + [0, 1, 2]) if rng.random() < .97 else rng.choice(['', '-1', '4294967295', '4294967296', 'x', '1x', '99999999999', '2147483648'])


def picture():
    """keys and data of one image"""
    kind = rng.random()
    keys = {}
    if style == 'big':
        w, h = rng.choice([(8192, 2048), (4096, 3000), (2000, 2000), (8192, 2049), (3000, 1500), (300, 200)])
        n = rng.choice([24, 32])
        if rng.random() < .3 and w * h < 13000000:
            raw = (bytes([rng.randrange(5)]) + bytes([rng.randrange(256)]) * (w * 4)) * h
            return {'f': 100}, b'\x89PNG\r\n\x1a\n' + P.chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6, 0, 0, 0)) + P.chunk(b'IDAT', zlib.compress(raw, 1)) + P.chunk(b'IEND', b'')
        return {'f': n, 's': w, 'v': h, 'o': 'z'}, zlib.compress(bytes([rng.randrange(256)]) * (w * h * n // 8), 1)
    if style == 'many':
        return {'f': 24, 's': 1, 'v': 1}, rng.randbytes(3)
    if kind < .5:
        n = rng.choice([24, 32, 32, 0])
        w, h = rng.randrange(1, 40), rng.randrange(1, 40)
        if rng.random() < .05:
            w, h = rng.choice([(200, 150), (8192, 1), (1, 8192), (8193, 1), (0, 5), (100000, 100000), (5461, 3), (700, 90)])
        keys = {'s': w, 'v': h}
        if n:
            keys['f'] = n
        each = 3 if n == 24 else 4
        data = P.samples(rng, min(w * h * each, 200000))
        if each == 4 and rng.random() < .5:
            data = bytes(255 if i % 4 == 3 else b for i, b in enumerate(data))
        if rng.random() < .04:
            data = data[:-1] if rng.random() < .5 else data + b'\0'
    else:
        keys = {'f': 100}
        data = P.png(rng)
        if rng.random() < .3:
            text = rng.choice(['x^2', 'a\tb\nc\x01d', 'h\u00e9llo \u65e5\u672c \U0001f600', '', '\x80', 'z' * 40000])
            body = b'selection-text\0'
            if rng.random() < .3:
                t = P.chunk(b'tEXt', body + text.encode('latin1', 'replace'))
            else:
                raw = text.encode() if rng.random() < .8 else b'ab\xff\xc3('
                t = P.chunk(b'iTXt', body + rng.choice([b'\0\0', b'\0\0', b'\0\0', b'\1\0']) + rng.choice([b'\0\0', b'en\0key\0', b'x']) + raw)
            data = data[:33] + t + data[33:]
    if rng.random() < .25:
        data = zlib.compress(data)
        keys['o'] = 'z'
        if rng.random() < .1:
            data = P.broken(rng, data)
    if rng.random() < .05 and data:
        data = P.broken(rng, data)
    if rng.random() < .02:
        keys['o'] = 'y'
    if rng.random() < .02:
        keys['f'] = rng.choice([1, 101, 4294967295])
    return keys, data


def text(keys):
    items = list(keys.items())
    rng.shuffle(items)
    s = ','.join('%s=%s' % kv for kv in items)
    if rng.random() < .02:
        s += rng.choice([',', ',,', ',i', ',i=', '=', ',ab=1', ',j=5', ',S=3,O=4,N=1', ',a=', ' '])
    if rng.random() < .003:
        s += ',j=' + 'x' * rng.randrange(1900, 2100)
    return s.encode()


def b64(data):
    s = base64.b64encode(data)
    if rng.random() < .3:
        s = s.rstrip(b'=')
    if rng.random() < .02 and s:
        at = rng.randrange(len(s))
        s = s[:at] + rng.choice([b'=', b'!', b'', b'\n', b'==', b'\xff']) + s[at + 1:]
    return s


def place(keys):
    for k, good, often in [('p', [1, 2, 3], .4), ('c', [1, 3, 5, 20], .4), ('r', [1, 2, 4, 30], .4), ('x', [0, 5, 10], .15), ('y', [0, 5, 10], .15),
                           ('w', [1, 5, 10, 500], .15), ('h', [1, 5, 10, 500], .15), ('X', [1, 5, 9, 10], .15), ('Y', [1, 5, 19, 20], .15),
                           ('z', [-1, 0, 0, 1, 5, -5, -1073741824, -1073741825, -2147483648], .4), ('C', [0, 1], .5), ('V', [0, 1], .1)]:
        if rng.random() < often:
            keys[k] = number(rng, good)
    if rng.random() < .02:
        keys[rng.choice('cr')] = rng.choice([4096, 4097, 100000, 4294967295])
    if rng.random() < .01:
        keys['U'] = 1


def quiet(keys):
    if rng.random() < .15:
        keys['q'] = number(rng, [0, 1, 2])


def send(body):
    row = rng.randrange(ROWS)
    cw, ch = (10, 20) if rng.random() < .9 else (rng.randrange(1, 20), rng.randrange(1, 40))
    avail = 0 if rng.random() < .01 else 1
    if rng.random() < .03:
        op('B', data=body[:rng.randrange(len(body) + 1)])       # one that is never finished
    op('A', line[row], rng.randrange(0, 40), alt, cw, ch, ROWS, avail, rng.randrange(1, 1 << 30), data=body)


def command():
    global sent
    r = rng.random()
    keys = {}
    who = rng.random()
    if who < (.98 if style == 'many' else .6):
        keys['i'] = rng.choice(ids) if style != 'many' or rng.random() < .1 else rng.randrange(1, 3000)
    elif who < .8:
        keys['I'] = number(rng, [1, 2, 3])
    if who > .99:
        keys['i'] = 5
        keys['I'] = 1
    quiet(keys)
    if r < (.85 if style == 'many' else .7 if style else .55):
        how = rng.random()
        if how > .15:
            keys['a'] = 'T' if how > .4 else 't' if how > .22 else 'q'
        more, data = picture()
        keys.update(more)
        if full and rng.random() < .98:
            keys.pop('I', None)
            keys.update(a='T', i=rng.randrange(1, 100000), c=1, r=1)
            s = b64(data)
            send(b'G' + text(keys) + b';' + s)
            return
        if keys.get('a') == 'T' or rng.random() < .1:
            place(keys)
        if rng.random() < .02:
            keys['t'] = rng.choice(['f', 's', 'd', 'dd'])
        s = b64(data)
        if rng.random() < .3 and len(s) > 8:
            at, first = 0, True
            size = rng.choice([4, 8, 100, 4096, 1 << 30]) if len(s) < 4000 else rng.choice([4096, 65536])
            while at < len(s):
                last = at + size >= len(s)
                head = dict(keys) if first else {}
                head['m'] = 0 if last else 1
                if not first and rng.random() < .02:
                    quiet(head)
                if rng.random() < .01:
                    command()                   # something else comes between
                if rng.random() < .005:
                    return
                send(b'G' + text(head) + b';' + s[at:at + size])
                at += size
                first = False
            return
        send(b'G' + text(keys) + (b';' + s if rng.random() < .99 else b''))
    elif r < (.96 if style == 'many' else .8):
        keys['a'] = 'p'
        place(keys)
        send(b'G' + text(keys) + (b';AAAA' if rng.random() < .02 else b';' if rng.random() < .3 else b''))
    elif r < .97:
        keys['a'] = 'd'
        if rng.random() < .95:
            keys['d'] = rng.choice('iipqxyIPX' if style == 'many' else 'aiicpqxyznr' + 'AIICPQXYZNR' + 'k')
        for k, good, often in [('x', [1, 5, 12, 20], .6), ('y', [1, 3, 5, 9], .6), ('p', [1, 2, 3], .2), ('z', [0, 1, -1, 5], .5)]:
            if rng.random() < often:
                keys[k] = number(rng, good)
        if keys.get('d') in ('r', 'R'):
            keys['x'], keys['y'] = rng.randrange(8), rng.choice([3, 7, 4294967295])
        send(b'G' + text(keys))
    else:
        send(rng.choice([b'G', b'G;', b'Ga=x,i=3;AAAA', b'Ga=f,i=2', b'Gm=1;AAAA', b'Gm=0;AAAA', b'Gq=1,m=0;', b'Gi=1', b'Ga=d', b'Gm=0,q=2;AAA=']))


state()
for i in range(count):
    if f.tell() > 13000000:                     # the test reads it into one array
        break
    if rng.random() < (.97 if full else .75):
        command()
    else:
        move()
    if rng.random() < (.04 if style else .3):
        op('V', *rng.choice([(0, ROWS), (0, ROWS), (-1, ROWS + 1), (3, 7)]))
    if rng.random() < (.05 if style == 'big' else .1):
        op('X')                                 # a frame has been drawn: PNGs keep only their bytes
    if rng.random() < .05:
        op('E', rng.choice(line + hist))
    if style == 'big' and rng.random() < .4:
        op('S', 0, rng.randrange(ROWS), 80, 1)
    if rng.random() < .05:                      # an image is selected and copied
        op('S', rng.randrange(60), rng.randrange(-3, ROWS), rng.choice([1, 1, 5, 60]), rng.choice([1, 1, 2, 9]))
    if rng.random() < .0005:
        op('Z')
op('S', 0, 0, 80, ROWS)
op('V', 0, ROWS)
op('.')
f.close()
