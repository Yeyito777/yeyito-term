"""Cases for the clipboard test: clip_cases.py FILE COUNT SEED.
A kind (P a request, D data to send, B OSC 52's base64) and three texts, each
with its length before it as a little-endian int."""
import base64, random, struct, sys

path, count, seed = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
r = random.Random(seed)
TOKEN = b'QUJDREVGR0hJSktMTU5PUFFSU1RVVldY'
b64 = base64.b64encode
types = [b'image/png', b'text/plain', b'image/jpeg', b'.', b'text/html', b'a/b', b'text/plain;charset=utf-8', b'x/' + b'y' * 253, b'x/' + b'y' * 254,
         b'UTF8_STRING', b'image/', b'/png', b'a/b/c', b'', b'\x01/a', 'é/a'.encode()]


def spoil(s):
    s = bytearray(s)
    for _ in range(r.randint(1, 3)):
        k = r.randint(0, 2)
        at = r.randint(0, len(s))
        if k == 0:
            s.insert(at, r.choice(b'=:;+/ Ax-\n'))
        elif s:
            at = min(at, len(s) - 1)
            if k == 1:
                del s[at]
            else:
                s[at] = r.choice(b'=:+/ Ax\t')
    return bytes(s).replace(b'\0', b'')


def request():
    fields = [b'type=read'] if r.random() < 0.97 else [b'type=write']
    if r.random() < 0.7:
        fields.append(b'pw=' + r.choice([TOKEN, TOKEN, TOKEN[:-1], TOKEN + b'x', b'', b'z' * 256, b'z' * 257, b'secret']))
    if r.random() < 0.7:
        fields.append(b'name=' + r.choice([b64(b'Paste event'), b64(b'Paste event'), b64(b'Paste evenT'), b64(b'x' * r.randint(0, 40)), b'%%%%']))
    if r.random() < 0.3:
        fields.append(b'loc=primary')
    if r.random() < 0.2:
        fields.append(r.choice([b'', b'mime=x', b'pw=two', b'x' * r.randint(1, 1100)]))
    if r.random() < 0.3:
        r.shuffle(fields)
    good = types[:7] if r.random() < 0.8 else types
    mimes = [r.choice(good) for _ in range(r.choice([1, 1, 2, 3, 6, 40]))]
    if r.random() < 0.05:
        mimes = [b'a/%d' % i for i in range(r.randint(30, 35))]
    payload = b64(r.choice([b' ', b' ', b'\n', b'  \t']).join(mimes) + r.choice([b'', b'', b' ']))
    meta = b':'.join(fields)
    if r.random() < 0.15:
        meta = spoil(meta)
    if r.random() < 0.15:
        payload = spoil(payload)
    return b'P', meta, payload, b''


out = bytearray()
for _ in range(count):
    k = r.random()
    if k < 0.6:
        case = request()
    elif k < 0.7:
        case = b'D', r.choice(types[:7]), r.randbytes(r.choice([0, 1, 2, 3, 4095, 4096, 4097, 9000])), r.choice([b'', TOKEN])
    else:
        text = b64(r.randbytes(r.randint(0, 60)) if r.random() < 0.5 else b'some text ' * r.randint(0, 9))
        case = b'B', spoil(text) if r.random() < 0.5 else text, b'', b''
    out += case[0]
    for part in case[1:]:
        out += struct.pack('<i', len(part)) + part
open(path, 'wb').write(out)
