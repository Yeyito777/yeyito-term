"""Make files for the PNG and zlib tests: every kind of PNG, and broken ones.

    python3 png_cases.py OUT COUNT SEED

OUT is one file: for each case a kind (0 PNG, 1 a zlib stream), a length, and
the bytes, numbers as 4 bytes, low first; it ends with kind -1."""
import random, struct, sys, zlib


def chunk(kind, data):
    return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))


def deflate(rng, raw):
    level = rng.choice([0, 1, 6, 6, 9])
    strategy = rng.choice([0, 0, 0, 1, 2, 3, 4])
    c = zlib.compressobj(level, zlib.DEFLATED, 15, rng.choice([1, 8, 9]), strategy)
    out = b''
    if rng.random() < .3:
        cut = rng.randrange(len(raw) + 1)
        out = c.compress(raw[:cut]) + c.flush(rng.choice([zlib.Z_SYNC_FLUSH, zlib.Z_FULL_FLUSH, zlib.Z_BLOCK]))
        raw = raw[cut:]
    return out + c.compress(raw) + c.flush()


def samples(rng, n):
    kind = rng.randrange(5)
    if kind == 0:
        return rng.randbytes(n)
    if kind == 1:
        return bytes([rng.randrange(256)]) * n
    if kind == 2:
        some = rng.randbytes(rng.randrange(1, 40))
        return (some * (n // len(some) + 1))[:n]
    if kind == 3:
        return bytes((i * 3 >> 4) & 255 for i in range(n))
    out = bytearray()
    while len(out) < n:
        if rng.random() < .5 or not out:
            out += rng.randbytes(rng.randrange(1, 12))
        else:
            at = rng.randrange(len(out))
            out += out[at:at + rng.randrange(3, 300)]
    return bytes(out[:n])


def png(rng):
    color = rng.choice([0, 2, 3, 4, 6, 6, 2])
    depth = rng.choice({0: [1, 2, 4, 8, 16], 2: [8, 8, 16], 3: [1, 2, 4, 8], 4: [8, 16], 6: [8, 8, 16]}[color])
    big = rng.random() < .04
    w, h = rng.randrange(1, 900 if big else 40), rng.randrange(1, 700 if big else 40)
    if rng.random() < .01:
        w, h = rng.choice([(8192, 2), (1, 8192), (8192, 9), (8193, 1), (1, 8193), (0, 4), (4, 0)])
    planes = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[color]
    inter = rng.random() < .3
    passes = [(w, h)]
    if inter:
        passes = [((w - x + dx - 1) // dx, (h - y + dy - 1) // dy) for x, y, dx, dy in
                  [(0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2)]]
    raw = b''
    one = rng.choice([None, None, 0, 1, 2, 3, 4])
    for pw, ph in passes:
        if pw <= 0 or ph <= 0:
            continue
        n = (pw * planes * depth + 7) // 8
        body = samples(rng, n * ph)
        raw += b''.join(bytes([rng.randrange(5) if one is None else one]) + body[i * n:i * n + n] for i in range(ph))
    if rng.random() < .05:
        raw += rng.randbytes(rng.randrange(1, 2000))
    if rng.random() < .02:
        raw = raw[:rng.randrange(len(raw) + 1)]
    data = deflate(rng, raw)
    if rng.random() < .03:
        data = data[:-rng.randrange(1, 12)]     # cut short, with the file still whole
    out = b'\x89PNG\r\n\x1a\n'
    bare = rng.random() < .02
    if bare:
        out += chunk(b'CgBI', b'\x50\x00\x20\x02')
        data = data[2:]
    out += chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, depth, color, 0, 0, inter))
    if rng.random() < .3:
        out += chunk(b'tEXt', b'Comment\0' + rng.randbytes(rng.randrange(60)))
    if color == 3:
        n = 1 << depth
        out += chunk(b'PLTE', rng.randbytes(3 * n))
        if rng.random() < .5:
            out += chunk(b'tRNS', rng.randbytes(rng.randrange(1, n + 1)))
    elif color in (0, 2) and rng.random() < .4:
        top = 1 << depth
        # often a colour the picture has
        out += chunk(b'tRNS', b''.join(struct.pack('>H', rng.choice([0, top - 1, rng.randrange(top)])) for _ in range(planes)))
    at = 0
    while at < len(data) or at == 0:
        n = rng.choice([1, 7, 100, 8192, 65536, 1 << 30]) if rng.random() < .5 else 1 << 30
        if len(data) > 3000:
            n = max(n, 500)
        out += chunk(b'IDAT', data[at:at + n])
        at += n
        if rng.random() < .05:
            out += chunk(b'IDAT', b'')
    if rng.random() < .1:
        out += chunk(b'tIME', bytes(7))
    return out + chunk(b'IEND', b'')


def broken(rng, data):
    data = bytearray(data)
    how = rng.randrange(6)
    if how == 0:
        for _ in range(rng.randrange(1, 4)):
            data[rng.randrange(len(data))] = rng.randrange(256)
    elif how == 1:
        data = data[:rng.randrange(len(data))]
    elif how == 2:
        data[rng.randrange(len(data))] ^= 1 << rng.randrange(8)
    elif how == 3:
        at = rng.randrange(len(data))
        del data[at:at + rng.randrange(1, 5)]
    elif how == 4:
        at = rng.randrange(min(len(data), 60))
        data[at] ^= 1 << rng.randrange(8)
    else:
        data += rng.randbytes(rng.randrange(1, 30))
    return bytes(data)


out, count, seed = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
rng = random.Random(seed)
with open(out, 'wb') as f:
    for i in range(count):
        if rng.random() < .3:
            kind, data = 1, deflate(rng, samples(rng, rng.choice([0, 1, 50, 3000, 200000 if i % 9 == 0 else 700])))
        else:
            kind, data = 0, png(rng)
        if rng.random() < .35:
            data = broken(rng, data)
        if f.tell() + len(data) > 16000000:     # the test reads it into one array
            break
        f.write(struct.pack('<ii', kind, len(data)) + data)
    f.write(struct.pack('<ii', -1, 0))
