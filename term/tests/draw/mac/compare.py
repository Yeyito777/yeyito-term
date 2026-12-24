"""How far apart overtime.sh's pictures are: compare.py OUT_DIR. Counts pixels off by more
than 1, 8 and 40, and leaves N.cmp.png: the C's, ours, the difference."""
import sys, glob, os; from PIL import Image; import numpy as np
for f in sorted(glob.glob(sys.argv[1] + '/*.c.png'), key=lambda f: int(os.path.basename(f).split('.')[0])):
    a = Image.open(f).convert('RGB'); b = Image.open(f.replace('.c.png', '.n.png')).convert('RGB')
    d = abs(np.asarray(a).astype(int) - np.asarray(b).astype(int)).max(2)
    rows = [int((d[4 + i * 28:32 + i * 28] > 40).sum()) for i in range((a.height - 8) // 28)]
    print(os.path.basename(f)[:-6], a.size, [(t, int((d > t).sum())) for t in (1, 8, 40)], 'rows', {i: r for i, r in enumerate(rows) if r})
    o = Image.new('RGB', (a.width, a.height * 3)); o.paste(a, (0, 0)); o.paste(b, (0, a.height)); o.paste(Image.fromarray(np.minimum(d * 4, 255).astype('uint8')), (0, a.height * 2)); o.save(f.replace('.c.png', '.cmp.png'))
