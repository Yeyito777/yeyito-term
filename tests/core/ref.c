/* The C terminal (st.c) behind a test: it does what a script of operations
 * says (gen.c writes them) and gives a number for its whole state after each.
 * main.cbang does the same with the C! one. Needs -I to the C sources.
 *
 *   ref SCRIPT OUT WIDTHS [STEP]     with STEP, that state is printed instead;
 *                                    WIDTHS "-" asks the system's wcwidth()
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <locale.h>
#include <pwd.h>
#ifdef __APPLE__
#include <util.h>
#else
#include <pty.h>
#endif
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#include <wchar.h>

static ssize_t mockwrite(int fd, const void *p, size_t n);
static int mockwidth(wchar_t u);
#define write(fd, p, n) mockwrite(fd, p, n)
#define wcwidth(u) mockwidth(u)
#define fprintf(...) ((void)0)
#define putc(...) ((void)0)
#include "st-ref.c"
#undef write
#undef fprintf
#undef putc
#undef wcwidth

char *utmp, *scroll, *stty_args = "", *vtiden = "\033[?1;2c", *termname = "st-256color";
wchar_t *worddelimiters = L" ";
int allowaltscreen = 1, allowwindowops = 0;
unsigned int tabspaces = 8, defaultfg = 256, defaultbg = 257, defaultcs = 258;
VimNav vimnav;

/* ---- what is compared ---- */
static uint32_t calls, sent, printed;
static void mix(uint32_t *h, uint32_t v) { *h = (*h ^ v) * 16777619u; *h ^= *h >> 15; }
static int verbose;
static void call(int id, int a, int b, int c, int d) {
	if (verbose > 1) printf("  call %d %d %d %d %d\n", id, a, b, c, d);
	mix(&calls, id); mix(&calls, a); mix(&calls, b); mix(&calls, c); mix(&calls, d);
}
static void calltext(int id, const char *s) {
	size_t n = s ? strlen(s) : 0;
	call(id, (int)n, 0, 0, 0);
	for (size_t i = 0; i < n; i++) mix(&calls, (uchar)s[i]);
}

static ssize_t mockwrite(int fd, const void *p, size_t n) {
	const uchar *s = p;
	for (size_t i = 0; i < n; i++) {
		if (fd == 1 && !s[i]) continue;
		mix(fd == 1 ? &printed : &sent, s[i]);
		if (verbose) printf("  %s %d\n", fd == 1 ? "print" : "send", s[i]);
	}
	return (ssize_t)n;
}
void macos_pty_write(const char *s, size_t n) { mockwrite(9, s, n); }

static signed char widths[0x110000];
static int mockwidth(wchar_t u) { return u < 0 || u >= 0x110000 ? -1 : widths[u]; }
static void loadwidths(const char *name) {
	char l[200]; unsigned a, b; int w;
	if (!strcmp(name, "-")) {
		if (!setlocale(LC_CTYPE, "en_US.UTF-8")) { fputs("no UTF-8 locale\n", stderr); exit(2); }
		for (a = 0; a < 0x110000; a++) widths[a] = (signed char)wcwidth((wchar_t)a);
		return;
	}
	FILE *f = fopen(name, "r");
	if (!f) { perror(name); exit(2); }
	while (fgets(l, sizeof l, f)) if (sscanf(l, "%x %x %d", &a, &b, &w) == 3) for (; a <= b && a < 0x110000; a++) widths[a] = w;
	fclose(f);
}

/* ---- the window ---- */
static unsigned int winmode;
static int curshape = 2;
void xbell(void) { call(1, 0, 0, 0, 0); }
void xcleanup(void) {}
void xclipcopy(void) { call(2, 0, 0, 0, 0); }
void xsetsel(char *s) { calltext(3, s); free(s); }
void xloadcols(void) { call(4, 0, 0, 0, 0); }
int xsetcolorname(int i, const char *s) {
	if (i < 0 || i >= 265 || (s && s[0] != '#')) return 1;
	call(5, i, 0, 0, 0); calltext(6, s);
	return 0;
}
int xgetcolor(int i, unsigned char *r, unsigned char *g, unsigned char *b) {
	if (i < 0 || i >= 265) return 1;
	*r = i * 7; *g = i * 13 + 1; *b = i;
	return 0;
}
void xseticontitle(char *s) { calltext(7, s); }
void xsettitle(char *s) { calltext(8, s); }
void xsetcwd(char *s) { calltext(9, s); }
int xgetcursor(void) { return curshape; }
int xsetcursor(int c) { if (!BETWEEN(c, 0, 7)) return 1; call(10, c, 0, 0, 0); curshape = c; return 0; }
void xsetmode(int set, unsigned int f) { call(11, !!set, f, 0, 0); MODBIT(winmode, set, f); }
int xismode(unsigned int f) { return !!(winmode & f); }
void xresetmode(void) { call(12, 0, 0, 0, 0); winmode = winmoderestore(winmode); }
int xgpuenabled(void) { return 1; }
int xgraphicsavailable(void) { return 1; }
void xgetdimensions(int *w, int *h, int *cw, int *ch) { if (w) *w = 803; if (h) *h = 611; if (cw) *cw = 9; if (ch) *ch = 19; }
void xsetgraphicsmode(int s) { call(13, s, 0, 0, 0); }
void xsetpointermotion(int s) { call(14, s, 0, 0, 0); }
void xsetmousecursor(int s) { call(15, s, 0, 0, 0); }
void xclip5522read(const Clip5522Request *r) { (void)r; }
int clip5522_parse_read(const char *m, const char *p, Clip5522Request *r) { (void)r; calltext(16, m); calltext(16, p); return 1; }
void clip5522_request_free(Clip5522Request *r) { (void)r; }
static uint32_t cellmix(const Glyph *g) { uint32_t h = 7; mix(&h, g->u); mix(&h, g->mode); mix(&h, g->fg); mix(&h, g->bg); return h; }
int xstartdraw(void) { return 1; }
void xdrawline(Line l, int x1, int y, int x2) {
	uint32_t h = 1;
	for (int x = x1; x < x2; x++) mix(&h, cellmix(&l[x]));
	call(17, x1, y, x2, (int)h);
}
void xdrawcursor(int x, int y, Glyph g, int ox, int oy, Glyph og) { call(18, x, y, ox, oy); call(18, (int)cellmix(&g), (int)cellmix(&og), 0, 0); }
void xfinishdraw(void) { call(19, 0, 0, 0, 0); }
void xximspot(int x, int y) { call(20, x, y, 0, 0); }

void vimnav_enter(void) { call(30, 0, 0, 0, 0); }
void vimnav_exit(void) { call(31, 0, 0, 0, 0); }
int tisvimnav(void) { return vimnav.mode != 0; }
int vimnav_terminal_owned(void) { return vimnav.forced; }
void vimnav_set_zsh_cursor(int p) { call(32, p, 0, 0, 0); }
void vimnav_set_zsh_visual(int a, int b, int c) { call(33, a, b, c, 0); }
void sshind_hide(void) { call(34, 0, 0, 0, 0); }
void sshind_show(const char *s) { calltext(35, s); }
void search_invalidate_cache(void) {}

void smoothscroll_decsclm(int s) { call(40, s, 0, 0, 0); }
static int appmode;
void smoothscroll_app_mode(int s) { call(41, s, 0, 0, 0); appmode = s; }
int smoothscroll_app_state(void) { return appmode; }
void smoothscroll_app_osc(int n, char **a) { call(42, n, 0, 0, 0); for (int i = 0; i < n; i++) calltext(43, a[i]); }
int smoothscroll_copy_row(const void *l) { (void)l; return INT_MIN; }
void smoothscroll_region(int t, int b, int o, int n) { call(44, t, b, o, n); }
void smoothscroll_frame(void) {}
void smoothscroll_drawextra(void) {}

void persist_save(void) {}
void persist_cleanup(void) {}
int persist_is_ephemeral(void) { return 0; }
const char *persist_get_altcmd(void) { return ""; }
const char *persist_get_cwd(void) { return ""; }
void persist_set_cwd(const char *s) { calltext(50, s); }
void persist_set_altcmd(const char *s) { calltext(51, s); }

/* ---- images: enough of graphics.c for lines to matter ----
 * ESC _ G p COLS ROWS MOVE ; anything ESC \ puts one at the cursor. */
#define NPLACE 32
static struct Place { int on, id, col, cols, rows, alt; Line anchor; char text[16]; } place[NPLACE];
static int nextid = 1;
int graphics_handle_apc(const char *d, size_t n, Line anchor, int column, int alt, int cw, int ch, int rows,
		int (*row)(Line, int), int ok, GraphicsCommandResult *r) {
	(void)row;
	memset(r, 0, sizeof *r);
	call(60, (int)n, column, alt, cw * 1000 + ch + rows * 100000 + ok);
	for (size_t i = 1; i < n; i++) mix(&calls, (uchar)d[i]);
	if (n < 5 || d[1] != 'p') return 0;
	r->columns = d[2] & 15; r->rows = d[3] & 15; r->move_cursor = d[4] & 1; r->redraw = 1;
	if (r->columns < 1) r->columns = 1;
	if (r->rows < 1) r->rows = 1;
	for (int i = 0; i < NPLACE; i++) if (!place[i].on) {
		struct Place *p = &place[i];
		p->on = 1; p->id = nextid++; p->col = column; p->cols = r->columns; p->rows = r->rows; p->alt = alt; p->anchor = anchor;
		snprintf(p->text, sizeof p->text, "<%d>", p->id);
		break;
	}
	if (d[4] & 2) r->response_len = (size_t)snprintf(r->response, sizeof r->response, "\033_GOK\033\\");
	return 1;
}
void graphics_recycle_line(Line l) { for (int i = 0; i < NPLACE; i++) if (place[i].on && l && place[i].anchor == l) place[i].on = 0; }
void graphics_reanchor_line(Line o, Line n) { for (int i = 0; i < NPLACE; i++) if (place[i].on && place[i].anchor == o) place[i].anchor = n; }
void graphics_reanchor_line_address(uintptr_t o, Line n) { graphics_reanchor_line((Line)o, n); }
void graphics_reflow_line(Line o, int off, int cols, long long first, GraphicsReflowLineAt at, void *cx) {
	static struct Place *moved;
	(void)moved;
	for (int i = 0; i < NPLACE; i++) if (place[i].on && place[i].anchor == o) {
		long long x = (long long)off + place[i].col;
		/* Walk the actual rows, excluding the gap before a wide glyph. */
		long long row = first;
		Line n = at(cx, row);
		while (n) {
			int used = cols - !!(n[cols - 1].mode & 16384);
			if (x < used || !used) break;
			x -= used;
			n = at(cx, ++row);
		}
		if (!n) { place[i].on = 0; continue; }
		place[i].anchor = n;
		place[i].col = (int)(x % cols);
	}
}
int graphics_line_extent(Line l) { int e = 0; for (int i = 0; i < NPLACE; i++) if (place[i].on && place[i].anchor == l) e = MAX(e, place[i].col + 1); return e; }
void graphics_clear_buffer(int alt) { call(61, alt, 0, 0, 0); for (int i = 0; i < NPLACE; i++) if (place[i].alt == alt) place[i].on = 0; }
void graphics_reset(void) { call(62, 0, 0, 0, 0); for (int i = 0; i < NPLACE; i++) place[i].on = 0; }
size_t graphics_placement_count(void) { size_t n = 0; for (int i = 0; i < NPLACE; i++) n += place[i].on; return n; }
int graphics_selection_png(int a, int (*r)(Line, int), GraphicsSelectionCallback s, void *c, unsigned char **p, size_t *n) { (void)a; (void)r; (void)s; (void)c; (void)p; (void)n; return 0; }
size_t graphics_text_objects(int alt, int (*row)(Line, int), GraphicsTextObject *o, size_t max) {
	size_t n = 0;
	for (int i = 0; i < NPLACE && n < max; i++) {
		int r = place[i].on && place[i].id % 2 && place[i].alt == alt ? row(place[i].anchor, alt) : INT_MIN;
		if (r != INT_MIN) o[n++] = (GraphicsTextObject){ place[i].col, r, place[i].cols, place[i].rows, place[i].text };
	}
	return n;
}
int graphics_row_has_text_object(int alt, int y, int (*row)(Line, int)) {
	GraphicsTextObject o[NPLACE];
	size_t n = graphics_text_objects(alt, row, o, NPLACE);
	for (size_t i = 0; i < n; i++) if (BETWEEN(y, o[i].row, o[i].row + o[i].rows - 1)) return 1;
	return 0;
}

/* ---- the state ---- */
static uint32_t H;
static void hi(const char *name, int v) { if (verbose) printf("%s %d\n", name, v); mix(&H, (uint32_t)v); }
static void hline(const char *name, int y, Line l, int cols) {
	uint32_t h = 3;
	for (int x = 0; x < cols; x++) mix(&h, cellmix(&l[x]));
	if (verbose) {
		printf("%s %d:", name, y);
		for (int x = 0; x < cols; x++) printf(" %x/%x/%x/%x", l[x].u, l[x].mode, l[x].fg, l[x].bg);
		printf("\n");
	}
	mix(&H, h);
}
static void state(int full) {
	int i;
	H = 2166136261u;
	hi("row", term.row); hi("col", term.col); hi("maxcol", term.maxcol); hi("histi", term.histi); hi("histn", term.histn); hi("scr", term.scr);
	hi("x", term.c.x); hi("y", term.c.y); hi("state", term.c.state); hi("attr", term.c.attr.mode); hi("fg", term.c.attr.fg); hi("bg", term.c.attr.bg);
	hi("top", term.top); hi("bot", term.bot); hi("mode", term.mode); hi("esc", term.esc);
	for (i = 0; i < 4; i++) hi("trantbl", term.trantbl[i]);
	hi("charset", term.charset); hi("icharset", term.icharset); hi("lastc", (int)term.lastc);
	hi("ocx", term.ocx); hi("ocy", term.ocy);
	for (i = 0; i < term.col; i++) if (term.tabs[i]) hi("tab", i);
	for (i = 0; i < term.row; i++) if (term.dirty[i]) hi("dirty", i);
	hi("sel.x", sel.ob.x);
	if (sel.ob.x != -1) {
		hi("sel.mode", sel.mode); hi("sel.type", sel.type); hi("sel.snap", sel.snap); hi("sel.alt", !!sel.alt);
		hi("sel.oby", sel.ob.y); hi("sel.oex", sel.oe.x); hi("sel.oey", sel.oe.y);
		hi("sel.nbx", sel.nb.x); hi("sel.nby", sel.nb.y); hi("sel.nex", sel.ne.x); hi("sel.ney", sel.ne.y);
	}
	for (i = 0; i < term.row; i++) hline("line", i, term.line[i], term.maxcol);
	for (i = 0; i < term.row; i++) hline("alt", i, term.alt[i], term.maxcol);
	for (i = 0; i < (full ? term.histn : MIN(term.histn, 2)); i++) hline("hist", i, term.hist[(term.histi - i + HISTSIZE) % HISTSIZE], term.maxcol);
	hi("calls", (int)calls); hi("sent", (int)sent); hi("printed", (int)printed);
	for (i = 0; i < NPLACE; i++) if (place[i].on) { hi("place", place[i].id); hi("  row", tlineviewrowslow(place[i].anchor, place[i].alt)); hi("  col", place[i].col); }
}
static void selstate(void) {
	uint32_t h = 5;
	char *s;
	for (int y = 0; y < term.row; y++) for (int x = 0; x < term.col; x++) mix(&h, !!selected(x, y));
	for (int y = -2; y < term.row; y++) mix(&h, !!selectedregion(1, y, 3, 2));
	call(70, (int)h, !!selection_active(), 0, 0);
	s = getsel();
	calltext(71, s);
	if (verbose) printf("  selected: %s\n", s ? s : "(none)");
	free(s);
	tdumpsel(); tdump();
}

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e3 + t.tv_nsec / 1e6; }
/* bench FILE COLS ROWS TIMES: the best time for the whole file */
static int bench(char **a) {
	static char buf[1 << 24];
	FILE *f = fopen(a[0], "rb");
	size_t n = f ? fread(buf, 1, sizeof buf, f) : 0;
	double best = 1e9;
	tnew(atoi(a[1]), atoi(a[2])); selinit(); cmdfd = 9;
	for (int i = atoi(a[3]); i--;) { double t = now(); ttyparse(buf, n); t = now() - t; if (t < best) best = t; }
	printf("C   %-14s %8.2f ms %8.1f MB/s\n", strrchr(a[0], '/') + 1, best, n / best / 1e3);
	double t = now(); tresize(atoi(a[1]) / 2 + 1, atoi(a[2])); printf("C   resize narrower %.2f ms", now() - t);
	t = now(); tresize(atoi(a[1]), atoi(a[2])); printf(", back %.2f ms (history %d)\n", now() - t, term.histn);
	int cols = atoi(a[1]), rows = atoi(a[2]), sum = 0;
	t = now();
	for (int i = 1; i <= 8; i++) tresize(i & 1 ? cols - i * 5 : cols, rows);
	printf("C   8 resizes %.2f ms", now() - t);
	t = now();
	for (int i = 0; i < term.histn; i += rows) { kscrollup(&(Arg){.i = rows}); for (int y = 0; y < rows; y++) for (int x = 0; x < cols; x++) sum += TLINE(y)[x].u; }
	printf(", scrolled back through it all in %.2f ms (%d)\n", now() - t, sum);
	return 0;
}

int main(int argc, char **argv) {
	if (argc > 5 && !strcmp(argv[1], "bench")) return loadwidths(argv[6]), bench(argv + 2);
	FILE *f = fopen(argv[1], "rb"), *o = NULL;
	long step = 0, want = argc > 4 ? atol(argv[4]) : -1;
	if (!f || (want < 0 && !(o = fopen(argv[2], "wb")))) { perror("ref"); return 2; }
	loadwidths(argv[3]);
	cmdfd = 9;
	for (int op; (op = getc(f)) != EOF; step++) {
		int32_t a[4] = { 0 };
		static const char *const args = "I3W1R2S3E4C0U1D1T1N1F0H0P0";
		const char *k = strchr(args, op);
		if (!k || fread(a, 4, (size_t)(k[1] - '0'), f) != (size_t)(k[1] - '0')) { fputs("bad script\n", stderr); return 2; }
		char *text = NULL;
		if (op == 'W' || op == 'T') { text = malloc((size_t)a[0] + 1); if (fread(text, 1, (size_t)a[0], f) != (size_t)a[0]) return 2; }
		if (step == want) verbose = 2;
		switch (op) {
		case 'I': selinit(); tnew(a[0], a[1]); selinit(); break;
		case 'W': ttyparse(text, (size_t)a[0]); break;
		case 'R': tresize(a[0], a[1]); break;
		case 'S': selstart(a[0], a[1], a[2]); break;
		case 'E': selextend(a[0], a[1], a[2], a[3]); break;
		case 'C': selclear(); break;
		case 'U': kscrollup(&(Arg){ .i = a[0] }); break;
		case 'D': kscrolldown(&(Arg){ .i = a[0] }); break;
		case 'T': ttywrite(text, (size_t)a[0], 1); break;
		case 'N': vimnav.mode = a[0] & 3; vimnav.forced = a[0] >> 2 & 1; vimnav.x = a[0] >> 3; vimnav.y = a[0] >> 5; break;
		case 'F': draw(); break;
		case 'H': selstate(); break;
		case 'P': break;
		}
		state(op == 'P' || step == want);
		if (step == want) { fflush(stdout); return 0; }
		if (o) fwrite(&H, 4, 1, o);
		free(text);
	}
	if (o) fclose(o);
	return 0;
}
