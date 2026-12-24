# Random frames for the test of images covered by text: OUT COUNT SEED
import random, struct, sys
out, count, seed = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
rng = random.Random(seed); f = open(out, 'wb')
ROWS, COLS, LINES = 12, 40, 60
def op(kind, *n): f.write(kind.encode() + struct.pack('<%di' % len(n), *n))
view = list(range(ROWS)); alive = []
def place():
    w, h = rng.randrange(1, 30), rng.randrange(1, 9)
    return [rng.randrange(1, 4), rng.choice([0, 1, 1, 2]), rng.randrange(3), rng.randrange(-3, COLS), rng.randrange(-3, ROWS),
            w, h, rng.choice([0, 0, 0, 5, -1]), rng.randrange(2), rng.choice([0, 0, 0, 3])]
clip = [0, 0, 0, 0, 0]
for frame in range(count):
    for _ in range(rng.choice([0, 1, 5, 20, 60])):       # a cell changes, or changes back
        op('G', rng.randrange(LINES), rng.randrange(COLS), rng.choice([32, 32, 47, 65]), rng.choice([0, 0, 0, 32, 512, 1024]), rng.choice([7, 7, 3]), rng.choice([0, 0, 4]))
    if rng.random() < .15:                              # lines move, or some are missing
        n = rng.randrange(1, 4); gone = view[:n]
        view = view[n:] + [rng.choice([-1] + [l for l in range(LINES) if l not in view]) for _ in gone]
        seen = set()
        view = [l if l not in seen and not seen.add(l) else -1 for l in view]
        for p in alive: p[4] -= n
    if rng.random() < .1: alive.append(place())
    if len(alive) > 5 or (alive and rng.random() < .05): alive.pop(rng.randrange(len(alive)))
    if alive and rng.random() < .04:                     # sent again, or something else about it
        p = rng.choice(alive); p[rng.choice([0, 0, 1, 2, 5, 6, 8, 9])] = rng.randrange(1, 5)
    if rng.random() < .05: clip = rng.choice([[0] * 5, [1, rng.randrange(5), rng.randrange(5, ROWS + 1), rng.randrange(9), rng.randrange(9, COLS + 1)]])
    if rng.random() < .03: op('N', rng.choice([0] * 9 + [1048576, 1048570, 1048500]))
    if rng.random() < .01: op('Z')
    op('V', *view)
    op('F', *clip, rng.choice([COLS, COLS, COLS - 9]), len(alive))
    for p in alive: f.write(struct.pack('<11i', *p, rng.random() < .8))
op('.')
