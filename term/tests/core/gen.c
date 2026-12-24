/* Scripts for ref.c and main.cbang: plausible output of programs, with all the
 * sequences st knows and every way of cutting them short, resizes, selections,
 * scrolling and input between them.
 *
 *   gen SEED OPS PLATFORM > SCRIPT               random
 *   gen file FILE COLS ROWS PLATFORM > SCRIPT    a recording, in random pieces
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t s = 1;
static uint32_t rnd(void) { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return (uint32_t)(s >> 16); }
static int r(int n) { return (int)(rnd() % (uint32_t)n); }
static int chance(int n) { return r(n) == 0; }

static char out[1 << 21];
static size_t n;
static int cols, rows, alt, echo, images;
static void c(int b) { if (n < sizeof out - 8) out[n++] = (char)b; }
static void str(const char *t) { while (*t) c(*t++); }
static void num(int v) { char b[20]; sprintf(b, "%d", v); str(b); }
static void utf(int u) {
	if (u < 0x80) c(u);
	else if (u < 0x800) c(0xC0 | u >> 6), c(0x80 | (u & 63));
	else if (u < 0x10000) c(0xE0 | u >> 12), c(0x80 | (u >> 6 & 63)), c(0x80 | (u & 63));
	else c(0xF0 | u >> 18), c(0x80 | (u >> 12 & 63)), c(0x80 | (u >> 6 & 63)), c(0x80 | (u & 63));
}
static void i32(int32_t v) { fwrite(&v, 4, 1, stdout); }
static void op(int o, int k, int a, int b, int d, int e) { int v[4] = { a, b, d, e }; putchar(o); for (int i = 0; i < k; i++) i32(v[i]); }
static void flush(int o) { if (!n) return; putchar(o); i32((int32_t)n); fwrite(out, 1, n, stdout); n = 0; }

static int wide(void) {
	static const int w[] = { 0x4e00, 0x65e5, 0x1f600, 0x1f468, 0xff21, 0x3042, 0x20000, 0x1f1e6, 0x231a, 0xac00 };
	return w[r(10)];
}
static void ch(void) {
	switch (r(40)) {
	case 0: case 1: case 2: utf(wide()); break;
	case 3: utf(0x300 + r(16)); break;               /* combining */
	case 4: utf(0x2500 + r(128)); break;
	case 5: utf(0xfe0e + r(2)); break;
	case 6: utf(0xa0 + r(0x2000)); break;
	case 7: utf(r(0x20000)); break;
	case 8: if (chance(4)) c(128 + r(128)); break;   /* broken UTF-8 */
	case 9: case 10: case 11: case 12: case 13: case 14: c(' '); break;
	default: c(33 + r(94));
	}
}
static void word(void) { for (int k = 1 + r(chance(6) ? 60 : 9); k--;) if (chance(5)) ch(); else c(33 + r(94)); }
static int arg(int max) { return chance(12) ? r(300) - 20 : 1 + r(max + 1); }
static void maybe(int max) { if (!chance(4)) num(arg(max)); }

static void sgr(void) {
	str("\033[");
	for (int k = r(4) + (chance(8) ? r(20) : 0), i = 0; i <= k; i++) {
		if (i) c(chance(30) ? ':' : ';');
		switch (r(9)) {
		case 0: str("38;5;"); num(r(270)); break;
		case 1: str("48;5;"); num(r(256)); break;
		case 2: str("38;2;"); num(r(258)); c(';'); num(r(256)); c(';'); num(r(256)); break;
		case 3: str("48;2;"); num(r(256)); c(';'); num(r(256)); if (!chance(9)) { c(';'); num(r(256)); } break;
		case 4: num(30 + r(20)); break;
		case 5: num(90 + r(20)); break;
		case 6: num(r(10)); break;
		case 7: num(20 + r(10)); break;
		case 8: if (chance(3)) str("58;5;3"); break;
		}
	}
	c('m');
}
static void mode(void) {
	static const int p[] = { 1, 5, 6, 7, 4, 2032, 0, 2, 12, 25, 9, 1000, 1002, 1003, 1004, 1006, 1034, 1048, 2004, 2026, 5522, 7778, 6, 7, 6, 777 };
	static const int q[] = { 0, 2, 4, 4, 20, 99 };
	int set = r(2);
	str("\033[");
	if (chance(4)) num(q[r(6)]), set = set && !chance(3);
	else { c('?'); num(p[r(26)]); if (chance(8)) { c(';'); num(p[r(26)]); } }
	c(set ? 'h' : 'l');
}
static void altscreen(void) {
	static const int p[] = { 1049, 1049, 1049, 47, 1047 };
	alt = !alt;
	if (chance(12)) alt = !alt;
	str("\033[?"); num(p[r(5)]); c(alt ? 'h' : 'l');
}
static void term(void) { switch (r(12)) { case 0: str("\033["); break; case 1: c(24); break; case 2: str("\033\033\\"); break; case 3: case 4: case 5: c(7); break; default: str("\033\\"); } }
static void osc(void) {
	static const char *const t[] = { "0;a title", "1;icon", "2;", "2;x;y", "777;vim-mode;enter", "777;vim-mode;exit", "777;cursor;12", "777;visual;start;4;line",
		"777;visual;end", "777;mouseshape;hand", "777;mouseshape;pointer", "777;graphics-cells;enter", "778;ssh;host", "778;ssh;exit", "2032;r;1;5;2;9", "779;/home/x", "780;nvim x",
		"104", "104;5", "110", "111", "112", "5522;a", "5522;type=read;Lg==", "52;c;aGk=", "10;#123456", "11;red", "4;7;#aabbcc", "4;999;#aabbcc", "", ";", "8;;http://x", "133;A", "12;", "99999;x" };
	static const char *const q[] = { "10;?", "11;?", "12;?", "4;3;?", "4;300;?" };
	str("\033]");
	if (!echo && chance(6)) str(q[r(5)]); else str(t[r(35)]);
	if (chance(6)) for (int k = r(1200); k--;) ch();
	term();
}
static void image(void) { str("\033_G"); if (chance(5)) str("a=q"); else { c('p'); num(1 + r(9)); num(1 + r(6)); num(r(4)); } c(';'); for (int k = r(90); k--;) c("ABCDabcd+/="[r(11)]); term(); }
static void csi(void) {
	static const char one[] = "@ABCDEFGIJKLMPSTXZade`bstu";
	str("\033[");
	if (chance(3)) { num(1 + r(rows + 2)); c(';'); num(1 + r(cols + 2)); c(chance(8) ? 'f' : 'H'); return; }
	switch (r(14)) {
	case 0: c('H'); break;
	case 1: if (!chance(5)) { num(1 + r(rows)); c(';'); num(1 + r(rows)); } c('r'); break;
	case 2: num(r(4)); c('J'); break;
	case 3: num(r(4)); c('K'); break;
	case 4: num(r(7)); c('n'); break;
	case 5: num(chance(2) ? 14 : 16); c('t'); break;
	case 6: { static const int p[] = { 2026, 5522, 7778, 2032, 2033, 1 }; c('?'); num(p[r(6)]); str("$p"); break; }
	case 7: num(r(9)); str(" q"); break;
	case 8: str(chance(2) ? ">2u" : chance(2) ? "<u" : ">1u"); break;
	case 9: maybe(3); c('g'); break;
	case 10: if (chance(3)) c('?'); num(r(400)); c(';'); num(r(9)); c(64 + r(63)); break;
	default: maybe(chance(3) ? cols : rows); c(one[r(26)]); break;
	}
}
static void esc(void) {
	static const char *const t[] = { "D", "E", "H", "M", "M", "M", "7", "8", "Z", "=", ">", "\\", "(0", "(B", ")0", ")B", "n", "o", "#8", "%G", "+0", "x", "k title\033\\", "Pq~~~\033\\", "^pm\033\\", "_apc\033\\" };
	c(27);
	str(t[r(26)]);
}
static void junk(void) {
	switch (r(8)) {
	case 0: c(r(32)); break;
	case 1: str("\033["); for (int k = r(12); k--;) c(32 + r(32)); if (chance(2)) c(r(256)); break;
	case 2: str("\033%@"); for (int k = r(20); k--;) c(r(256)); str("\033%G"); break;
	case 3: c(27); c(r(256)); break;
	case 4: str("\033[5i"); word(); str("\033[4i"); if (chance(3)) str("\033[0i"); if (chance(3)) str("\033[1i"); break;
	case 5: utf(0x80 + r(32)); break;
	case 6: if (chance(8)) str("\033c"); break;
	case 7: str("\033["); for (int k = r(700); k--;) c('0' + r(10)); c('A'); break;
	}
}
static void piece(void) {
	switch (r(30)) {
	case 0: case 1: case 2: sgr(); break;
	case 3: case 4: csi(); break;
	case 5: if (chance(2)) esc(); break;
	case 6: if (chance(3)) mode(); break;
	case 7: if (chance(3)) osc(); break;
	case 8: if (chance(8)) altscreen(); break;
	case 9: if (images && chance(2)) image(); break;
	case 10: if (chance(4)) junk(); break;
	case 11: c('\r'); break;
	case 12: c('\b'); break;
	case 13: c('\t'); break;
	case 14: case 15: case 16: case 17: str("\r\n"); break;
	case 18: str("\n"); break;
	case 19: for (int k = r(cols * 3); k--;) c(33 + r(94)); break;
	default: word(); c(' ');
	}
}

static void between(void) {
	switch (r(24)) {
	case 0: op('C', 0, 0, 0, 0, 0); cols = chance(15) ? 1 + r(400) : 1 + r(chance(4) ? 160 : 50); rows = chance(15) ? 1 + r(100) : 1 + r(24); op('R', 2, cols, rows, 0, 0); break;
	case 1: case 2: case 3:
		op('S', 3, r(cols), r(rows), r(3), 0);
		for (int k = 1 + r(3); k--;) op('E', 4, r(cols), r(rows), 1 + chance(3), k == 0 && chance(2));
		op('H', 0, 0, 0, 0, 0);
		break;
	case 4: op('U', 1, chance(3) ? -1 - r(3) : r(rows + 3), 0, 0, 0); break;
	case 5: op('D', 1, chance(3) ? -1 - r(3) : r(rows + 3), 0, 0, 0); break;
	case 6: for (int k = r(12); k--;) if (chance(6)) c(r(27)); else ch(); flush('T'); break;
	case 7: op('N', 1, chance(2) ? 0 : r(2048), 0, 0, 0); break;
	case 8: case 9: case 10: op('F', 0, 0, 0, 0, 0); break;
	case 11: op('C', 0, 0, 0, 0, 0); break;
	case 12: if (chance(20)) op('P', 0, 0, 0, 0, 0); break;
	}
}

/* A line for the history: mostly short, some of every kind, now and then longer than the screen is wide. */
static void line(void) {
	switch (r(12)) {
	case 0: break;
	case 1: for (int k = 1 + r(9); k--;) { sgr(); word(); c(' '); } str("\033[m"); break;
	case 2: for (int k = r(cols); k--;) utf(wide()); break;
	case 3: for (int k = r(cols * 4); k--;) c(33 + r(94)); break;
	case 4: str("\033[4"); c('0' + r(8)); c('m'); word(); str("\033[K\033[m"); break;
	case 5: for (int k = r(cols + 1); k--;) { str("\033[3"); c('0' + r(8)); c('m'); c(33 + r(94)); } str("\033[m"); break;
	default: for (int k = 1 + r(6); k--;) { word(); c(' '); }
	}
	if (images && chance(400)) image();
	str("\r\n");
}
static void size(void) { op('C', 0, 0, 0, 0, 0); cols = 1 + r(chance(3) ? 250 : 100); rows = 1 + r(chance(4) ? 90 : 30); op('R', 2, cols, rows, 0, 0); }

/* With the history full, or once around its ring: what happens to old lines. */
static void full(long ops) {
	for (int k = r(3) ? 33000 + r(3000) : r(33000); k--;) { line(); if (n > 5000) flush('W'); }
	flush('W');
	op('P', 0, 0, 0, 0, 0);
	while (ops-- > 0) {
		switch (r(16)) {
		case 0: case 1: case 2: size(); if (chance(2)) size(); break;
		case 3: case 4: op('U', 1, chance(2) ? r(33000) : r(200), 0, 0, 0); break;
		case 5: op('D', 1, chance(2) ? r(33000) : r(200), 0, 0, 0); break;
		case 6: case 7: str("\033[H"); for (int k = 1 + r(chance(3) ? 3000 : 60); k--;) { str("\033M"); if (chance(3)) { word(); c('\r'); } if (n > 5000) flush('W'); } break;
		case 8: case 9: case 10: for (int k = 1 + r(chance(4) ? 9000 : 100); k--;) { line(); if (n > 5000) flush('W'); } break;
		case 11: altscreen(); if (chance(2)) { flush('W'); size(); } break;
		case 12: images = 1; image(); break;
		case 13: piece(); break;
		default:
			flush('W');
			op('S', 3, r(cols), r(rows), r(3), 0);
			op('E', 4, r(cols), r(rows), 1 + chance(3), chance(2));
			op('H', 0, 0, 0, 0, 0);
			if (chance(2)) op('C', 0, 0, 0, 0, 0);
		}
		flush('W');
		if (chance(8)) op('F', 0, 0, 0, 0, 0);
		if (chance(12)) op('P', 0, 0, 0, 0, 0);
	}
}

int main(int argc, char **argv) {
	if (argc > 5 && !strcmp(argv[1], "file")) {
		FILE *f = fopen(argv[2], "rb");
		int left;
		if (!f) return 2;
		cols = atoi(argv[3]); rows = atoi(argv[4]);
		op('I', 3, cols, rows, atoi(argv[5]), 0);
		while ((left = 1 + r(chance(3) ? 4000 : 200))) {
			int b = 0;
			while (left-- && (b = getc(f)) != EOF) c(b);
			flush('W');
			if (b == EOF) break;
			if (chance(6)) op('F', 0, 0, 0, 0, 0);
		}
		op('P', 0, 0, 0, 0, 0); op('C', 0, 0, 0, 0, 0);
		op('R', 2, cols / 2 + 1, rows, 0, 0); op('P', 0, 0, 0, 0, 0);
		op('R', 2, cols + 9, rows + 7, 0, 0); op('P', 0, 0, 0, 0, 0);
		return 0;
	}
	if (argc < 4) return 2;
	s = strtoull(argv[1], 0, 10) * 0x9E3779B97F4A7C15ull + 1;
	for (int i = 0; i < 8; i++) rnd();
	cols = 1 + r(chance(6) ? 200 : 60); rows = 1 + r(chance(6) ? 60 : 16);
	echo = chance(6); images = chance(3);
	op('I', 3, cols, rows, atoi(argv[3]), 0);
	if (argc > 4) { full(atol(argv[2])); op('P', 0, 0, 0, 0, 0); return 0; }
	if (echo) { str("\033[12l"); flush('W'); }
	for (long k = atol(argv[2]); k-- > 0;) {
		for (int j = 1 + r(12); j--;) piece();
		if (chance(7) && n > 1) {       /* cut anywhere, in a sequence or a character */
			size_t all = n, at = 1 + (size_t)r((int)n - 1);
			char rest[8192];
			if (all - at < sizeof rest) { memcpy(rest, out + at, all - at); n = at; flush('W'); memcpy(out, rest, all - at); n = all - at; }
		}
		flush('W');
		between();
	}
	op('P', 0, 0, 0, 0, 0);
	return 0;
}
