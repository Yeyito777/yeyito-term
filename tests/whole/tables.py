"""Pages of characters and escape sequences written for the comparison, not
recorded: each gives (steps, size)."""
import json, os, random

here = os.path.dirname(os.path.abspath(__file__))
SIZE = (964, 804)
CLEAR = '\x1b[m\x1b[H\x1b[2J'


def pages(chars, cell=2, note=lambda c: ''):
    """Pages of 120 x 40 with each character in the middle of room of its own."""
    per, rows = 118 // cell, 38
    out = []
    for i in range(0, len(chars), per * rows):
        part = chars[i:i + per * rows]
        s = CLEAR + f'{ord(part[0][0]):x} to {ord(part[-1][0]):x}'
        for r in range(0, len(part), per):
            s += f'\x1b[{r // per + 2};1H' + ''.join(f'\x1b[{1 + k * cell}G{c}' for k, c in enumerate(part[r:r + per]))
        out.append((f'{ord(part[0][0]):x}', s.encode()))
    return out


def span(*r):
    return [chr(c) for a, b in r for c in range(a, b + 1)]


def boxes():
    s = pages(span((0x2500, 0x259f)), 2) + pages(span((0x2580, 0x259f), (0x25a0, 0x25ff), (0x1fb00, 0x1fbaf)), 3)
    j = CLEAR
    for a, b, c, d, e, f, g, h, i, l, m in ['┌─┬┐│├┼┤└┴┘', '┏━┳┓┃┣╋┫┗┻┛', '╔═╦╗║╠╬╣╚╩╝', '╭─┬╮│├┼┤╰┴╯']:
        j += (a + b * 5 + c + b * 5 + d + '\r\n' + (e + ' box ' + e + ' 日本' + e).replace('日本', '日本 ') + '\r\n' + f + b * 5 + g + b * 5 + h + '\r\n' + e + '█▓▒░ ' + e + '▁▂▃▄▅' + e + '\r\n' + i + b * 5 + l + b * 5 + m + '\r\n')
    for k in range(8):
        j += f'\x1b[3{k}m▀▄█▌▐▖▗▘▙▚▛▜▝▞▟\x1b[4{7 - k}m▀▄█▌▐▖▗▘▙▚▛▜▝▞▟\x1b[7m▀▄█▌▐\x1b[27;1m│┃─━╱╲╳\x1b[m\r\n'
    return s + pages(span((0x2800, 0x28ff)), 2) + [('joined', j.encode())], SIZE


def letters():
    s = pages(span((0x20, 0x7e), (0xa0, 0x24f)), 2) + pages(span((0x250, 0x2af), (0x370, 0x3ff), (0x400, 0x52f), (0x1e00, 0x1fff)), 2)
    s += pages(span((0x2010, 0x2027), (0x2030, 0x205e), (0x20a0, 0x20bf), (0x2100, 0x214f), (0x2190, 0x23ff)), 3)
    s += pages(span((0x2460, 0x24ff), (0x2600, 0x27bf), (0x2900, 0x2bff)), 3)
    s += pages(span((0xe0a0, 0xe0d4), (0xf000, 0xf0ff), (0x1d400, 0x1d4ff)), 3)
    s += pages(span((0x5d0, 0x5ea), (0x621, 0x64a), (0x905, 0x939), (0xe01, 0xe3a), (0x10d0, 0x10f0)), 3)
    return s + pages(span((0x3041, 0x30ff), (0x4e00, 0x4e80), (0xac00, 0xac60), (0xff01, 0xff60)), 3), SIZE


def emoji():
    s = pages(span((0x1f300, 0x1f64f)), 3) + pages(span((0x1f680, 0x1f6ff), (0x1f900, 0x1f9ff), (0x1fa70, 0x1faff)), 3)
    more = ['👍🏽', '👨‍👩‍👧', '🇨🇦🇵🇦', '❤️', '❤', '☺️', '1️⃣', '🏳️‍🌈', 'e\u0301', 'a\u0308\u0304', 'क्षि', 'ก็ํ', '한', '한', '\u200b|', '\u00ad|', 'x\u20e3', '👩🏿‍🚀', '⚠️ ⚠', '✔️ ✔', '\ufe0f']
    j = CLEAR + '\r\n'.join(f'{i:2} [{m}]' for i, m in enumerate(more))
    j += '\x1b[1;1H' + ''.join(f'\x1b[{i + 1};119H{m}' for i, m in enumerate(more))         # at the edge
    return s + [('joined ones', j.encode())], SIZE


def colours():
    s = CLEAR + ''.join(f'\x1b[48;5;{i}m{i:4}' + ('\x1b[m\r\n' if i % 24 == 23 else '') for i in range(256)) + '\x1b[m\r\n'
    for a in (0, 1, 2, 3, 4, 5, 7, 8, 9, 21, 53):
        s += f'\x1b[{a}mattr {a:2} Agj\x1b[m '
    s += '\r\n'
    for u in range(6):
        s += f'\x1b[4:{u}munderline {u} gjpqy\x1b[58;2;250;80;40m coloured\x1b[m   '
    s += '\r\n' + ''.join(f'\x1b[{b};3{c}m{b}{c}Ag\x1b[m ' for b in (0, 1, 2) for c in range(8)) + '\r\n' + ''.join(f'\x1b[{b}mXy\x1b[m' for b in list(range(90, 98)) + list(range(100, 108)))
    s += '\r\n' + ''.join(f'\x1b[48;2;{i * 2};{255 - i * 2};{128}m ' for i in range(120)) + ''.join(f'\x1b[38;2;{i * 2};{i};{255 - i * 2}m#' for i in range(120)) + '\x1b[m'
    s += '\r\n\x1b[1;3;4;9mall of them\x1b[m \x1b[7;1mreverse bold\x1b[m \x1b[8mhidden\x1b[m \x1b[2;31mfaint red\x1b[m'
    out = [('colours', s.encode())]
    for name, more in [('reverse', '\x1b[?5h'), ('not', '\x1b[?5l'), ('OSC 4', '\x1b]4;1;#00ff88\x07\x1b]4;20;rgb:ff/80/00\x07'), ('OSC 10', '\x1b]10;#ff0000\x07'), ('OSC 11', '\x1b]11;#203040\x07'),
                       ('OSC 12', '\x1b]12;#00ff00\x07'), ('asked', '\x1b]10;?\x07\x1b]11;?\x07\x1b]12;?\x07\x1b]4;1;?\x07'), ('back', '\x1b]104\x07\x1b]110\x07\x1b]111\x07\x1b]112\x07')]:
        out.append((name, more.encode()))
    return out + [(f'cursor {c}', f'\x1b[20;{c * 3 + 1}H\x1b[{c} q'.encode()) for c in range(8)], SIZE


def answers():
    """Things asked of the terminal; the answers are compared as well."""
    q = ['[c', '[>c', '[=c', '[>q', '[5n', '[6n', '[?6n', '[18t', '[14t', '[16t', '[?u', '[?2026$p', '[?2004$p', '[?1$p', '[4$p', '[?5522$p', '[?2032$p', '[x', 'Z', ']52;c;?\x07',
         'P+q544e;436f;524742\x1b\\', 'P$qm\x1b\\', 'P$q q\x1b\\', 'P$qr\x1b\\', '_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\x1b\\', '_Gi=32,s=1,v=1,a=q,t=x;AAAA\x1b\\', '[21t', '[?996n', '[?7777h', '[?7777l']
    return [(x, ('\x1b[10;20H\x1b' + x).encode()) for x in q], SIZE


def pictures():
    """Kitty pictures: one of 20 MB sent raw that is answered, and small ones placed, over and under text, moved and deleted."""
    import base64, zlib

    def send(what, w, h, raw, packed):
        d = base64.b64encode(zlib.compress(raw) if packed else raw).decode()
        c = [d[k:k + 4096] for k in range(0, len(d), 4096)]
        return ''.join('\x1b_G' + (f'{what},f=32,s={w},v={h}{",o=z" if packed else ""},' if k == 0 else '') + f'm={int(k < len(c) - 1)};{p}\x1b\\' for k, p in enumerate(c))

    def paint(w, h, seed):
        return b''.join(bytes((x * 255 // w, y * 255 // h, 200 if (x // 16 + y // 16 + seed) % 2 else 40, 255 if (x + y) % 97 else 90)) for y in range(h) for x in range(w))
    row = b''.join(bytes((x * 255 // 2400, x // 7 % 256, 255 - x * 255 // 2400, 255)) for x in range(2400))
    text = CLEAR + ''.join(f'\x1b[{y + 1};1Hrow {y} some text for a picture to lie on, with \x1b[44ma colour\x1b[m behind \x1b[4m it\x1b[m' for y in range(38))
    return [('text', text.encode()), ('20 MB', (send('a=T,i=1,c=60,r=20,C=1', 2400, 1600, row * 1600, False)).encode()),
            ('small', ('\x1b[25;5H' + send('a=T,i=2,C=1', 160, 120, paint(160, 120, 0), True)).encode()),
            ('under text', '\x1b[27;40H\x1b_Ga=p,i=2,p=2,z=-1,C=1\x1b\\'.encode()), ('sized', '\x1b[2;70H\x1b_Ga=p,i=2,p=3,c=30,r=4,C=1\x1b\\'.encode()),
            ('cut out', '\x1b[8;70H\x1b_Ga=p,i=2,p=4,x=30,y=20,w=70,h=50,X=3,Y=5,C=1\x1b\\'.encode()), ('scrolled', b'\x1b[40;1H\r\n\r\n\r\n'),
            ('typed over', '\x1b[10;10Hwritten over the picture\x1b[30;8Hand here'.encode()), ('one gone', b'\x1b_Ga=d,d=i,i=2,p=2\x1b\\'), ('all gone', b'\x1b_Ga=d,d=A\x1b\\')], SIZE


def fuzz(seed, steps=60, cols=120, rows=40):
    """Random text and sequences of every kind, many between two pictures."""
    r = random.Random(seed)
    word = lambda: r.choice(['word', 'x', 'é', '日本語', '👍', 'e\u0301', '─┼│', '█▄', 'tab\there', '  ', 'long' * r.randint(1, 40), '\x0e', '\x0f', 'qqxx'])

    def seq():
        n = lambda m: r.choice(['', str(r.randint(0, 3)), str(r.randint(0, m + 3))])
        k = r.randrange(12)
        if k < 3:
            return '\x1b[' + ';'.join(r.choice(['0', '1', '2', '3', '4', '4:3', '7', '9', '22', '24', '27', '31', '42', '95', '104', '38;5;%d' % r.randrange(256), '48;2;%d;%d;%d' % tuple(r.randrange(256) for _ in range(3)), '39', '49']) for _ in range(r.randint(1, 3))) + 'm'
        if k < 5:
            return f'\x1b[{n(rows)};{n(cols)}H'
        if k < 8:
            return f'\x1b[{n(rows if r.random() < .5 else cols)}{r.choice("ABCDEFGIJKLMPSTXZ@`abdeg")}'
        if k == 8:
            return r.choice(['\n', '\r', '\r\n', '\b', '\t', '\x1bD', '\x1bM', '\x1bE', '\x1bH', '\x1b7', '\x1b8', '\x1b(0', '\x1b(B', '\x1b)0', '\x1b#8' if r.random() < .1 else ''])
        if k == 9:
            a = r.randint(1, rows)
            return r.choice([f'\x1b[{a};{min(rows, a + r.randint(1, 20))}r', '\x1b[r', '\x1b[?6h', '\x1b[?6l', '\x1b[?7l', '\x1b[?7h', '\x1b[4h', '\x1b[4l', '\x1b[?7h', '\x1b[4l', '\x1b[?6l', '\x1b[r'])
        if k == 10:
            return r.choice(['\x1b[?1049h', '\x1b[?1049l', '\x1b[?25l', '\x1b[?25h', '\x1b[?5h\x1b[?5l', '\x1b[3J', '\x1b[2J', '\x1b[?2026h', '\x1b[?2026l', '\x1b[!p', '\x1bc']) if r.random() < .3 else ''
        return '\r\n' * r.randint(1, 5)
    out = []
    for i in range(steps):
        out.append((f'seed {seed}', (''.join(word() if r.random() < .5 else seq() for _ in range(r.randint(5, 400))) + '\x1b[?2026l').encode()))
    return out, SIZE


def each(name, f):
    """A table for each page, so each gets terminals of its own: the C mixes up
    glyphs when very many different ones have been shown."""
    return {f'{name}-{p[0].replace(" ", "-")}': lambda p=p, size=f()[1]: ([p], size) for p in f()[0]}


TABLES = {'boxes': boxes, **each('letters', letters), **each('emoji', emoji), 'colours': colours, 'answers': answers, 'pictures': pictures, 'random1': None, 'random2': None}
