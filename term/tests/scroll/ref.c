/* The C st's smooth scrolling, driven by a script against a pretend terminal:
 * scroll.cbang does the same with the C! one, and both must print the same.
 * The commands are at run() below. */
#include <math.h>
#include <string.h>
#include "render/smoothscroll.c"
#include "render/smoothscroll_term.c"

#define HIST 100
#define TROWS 48
#define TCOLS 64

static Glyph store[HIST + TROWS][TCOLS], altstore[TROWS][TCOLS];
static Line lines[HIST + TROWS], altlines[TROWS];
static int histn, scr, rows, cols, alt, fulldirts, nextid;
static unsigned mode;
static double clocknow;
static int hash;
static Line images[256];
static int nimages, nrecycled, recycledhash;
unsigned int defaultfg = 256, defaultbg = 257;

static void mix(int v) { hash = (int)(((unsigned)hash ^ (unsigned)v) * 16777619u); }
static void mixd(double v) { mix((int)llround(v * 1e6)); }
static int linehash(Line l, int a, int b)
{
	int keep = hash, r;
	hash = 5381;
	for (int x = a; x < b; x++) { mix(l[x].u); mix(l[x].mode); mix(l[x].fg); mix(l[x].bg); }
	r = hash; hash = keep;
	return r;
}
void graphics_detach_line(Line from, Line to, int keep)
{
	if (nimages < 256) images[nimages++] = to;
	printf("detach %d %d %d\n", linehash(from, 0, cols), linehash(to, 0, cols), keep);
}
void graphics_recycle_line(Line l)
{
	int j = 0;
	nrecycled++;
	recycledhash = (int)((unsigned)recycledhash + (unsigned)linehash(l, 0, 4));
	for (int i = 0; i < nimages; i++) if (images[i] != l) images[j++] = images[i];
	nimages = j;
}
static double fakeclock(void) { return clocknow; }
int xismode(unsigned f) { return (mode & f) != 0; }
int trow(void) { return rows; }
int tcol(void) { return cols; }
int tisaltscreen(void) { return alt; }
int tscrolled(void) { return scr; }
int thistlen(void) { return histn; }
void tfulldirt(void) { fulldirts++; }
Line tviewline(int y)
{
	int i = histn - scr + y;
	if (alt) return y >= 0 && y < rows ? altlines[y] : NULL;
	return i < 0 || i >= histn + rows ? NULL : lines[i];
}
void kscrollup(const Arg *a) { scr += MIN(a->i, histn - scr); }
void kscrolldown(const Arg *a) { scr -= MIN(a->i, scr); }

static void clipmix(int on, int t, int e, int l, int r)
{
	mix(on);
	if (on) { mix(t); mix(e); mix(l); mix(r); }
}
void xdrawline(Line line, int x1, int y, int x2)
{
	int t = 0, e = 0, l = 0, r = 0, on = smoothscroll_clip(x1, y, &t, &e, &l, &r);
	if (!on) t = e = l = r = 0;
	printf("draw %d %d %d %d shift %d clip %d %d %d %d %d plain %d seg %d\n", y, x1, x2, linehash(line, x1, x2),
	    (int)llround(smoothscroll_shift(x1, y) * 1e6), on, t, e, l, r, smoothscroll_plain(), smoothscroll_segment(y, x1, x2));
}
static void cell(int x, int y)
{
	int t, e, l, r;
	mixd(smoothscroll_shift(x, y));
	mix((int)ss_device_round(smoothscroll_shift(x, y) * 23, 1));
	int on = smoothscroll_clip(x, y, &t, &e, &l, &r);
	clipmix(on, t, e, l, r);
	on = smoothscroll_image_clip(x, y, &t, &e, &l, &r);
	clipmix(on, t, e, l, r);
}
static int copies(void)
{
	int n = reg.nabove + reg.nbelow + app.nabove + app.nbelow;
	for (int i = 0; i < APP_MAXRECTS; i++) n += app.rghost[i].nabove + app.rghost[i].nbelow;
	return n;
}
static void dump(void)
{
	int first, end;
	hash = 17;
	smoothscroll_rows(&first, &end);
	printf("state %d full %d pending %d wait %d scr %d rows %d %d view %d dirts %d app %d copies %d gone %d %d", (int)llround(clocknow * 1000),
	    smoothscroll_needs_full(), smoothscroll_pending(), (int)llround(smoothscroll_timeout() * 1000), scr, first, end,
	    (int)llround(smoothscroll_view_shift() * 1e6), fulldirts, smoothscroll_app_state(), copies(), nrecycled, recycledhash);
	for (int y = -3; y < rows + 3; y++)
		for (int x = 0; x < cols; x++) { cell(x, y); mix(smoothscroll_segment(y, x, cols)); mix(smoothscroll_segment(y, x, cols / 2)); }
	printf(" cells %d", hash);
	for (int y = -2; y < rows + 2; y++) {
		Line l = tviewline(y);
		if (!l) continue;
		smoothscroll_image(l);
		mix(smoothscroll_copy_row(l));
		for (int x = 0; x < cols; x++) cell(x, y);
	}
	for (int i = 0; i < nimages; i++) {
		int row = smoothscroll_copy_row(images[i]);
		smoothscroll_image(images[i]);
		mix(row);
		if (row != INT_MIN) for (int x = 0; x < cols; x++) cell(x, row);
	}
	smoothscroll_image(NULL);
	printf(" images %d %d\n", nimages, hash);
	smoothscroll_drawextra();
}
static void freshline(Line l) { int id = nextid++; for (int x = 0; x < TCOLS; x++) l[x] = (Glyph){ .u = id + (x & 7) * 1000, .bg = 257 }; }
static Line *rowp(int y) { return alt ? &altlines[y] : &lines[histn + y]; }

static void reset(int r, int c, int a, int enabled, int dur, int regions)
{
	nextid = 100;
	for (int i = 0; i < HIST + TROWS; i++) freshline(lines[i] = store[i]);
	for (int i = 0; i < TROWS; i++) freshline(altlines[i] = altstore[i]);
	histn = HIST; scr = 0; rows = r; cols = c; alt = a; mode = 0;
	nowms = fakeclock;
	smoothscroll_configure(enabled, dur, regions);
	fulldirts = nrecycled = recycledhash = nimages = 0;
}
static void scrollregion(int top, int bot, int orig, int n)
{
	int d = n < 0 ? -n : n;
	smoothscroll_region(top, bot, orig, n);
	if (d > bot - orig + 1) d = bot - orig + 1;
	for (int k = 0; k < d; k++) {
		Line l;
		if (n > 0) { l = *rowp(orig); for (int y = orig; y < bot; y++) *rowp(y) = *rowp(y + 1); *rowp(bot) = l; }
		else { l = *rowp(bot); for (int y = bot; y > orig; y--) *rowp(y) = *rowp(y - 1); *rowp(orig) = l; }
		freshline(l);
	}
}
static void output(void)
{
	Line first = lines[0];
	memmove(lines, lines + 1, (HIST + rows - 1) * sizeof(*lines));
	lines[HIST + rows - 1] = first;
	freshline(first);
	if (scr > 0 && scr < histn) scr++;
}
/* The arithmetic by itself */
static void engine(void)
{
	hash = 17;
	for (int i = -300; i <= 300; i++) {
		double v = i / 37.0;
		int a, b;
		mixd(ss_ease(v / 3)); mixd(ss_clamp(v, i & 3, 3 - (i & 3))); mix(ss_snap_rows(v)); mix(ss_snap_rows(i / 2.0));
		ss_visible_rows(v, 24, &a, &b); mix(a); mix(b);
		mix((int)ss_device_round(v * 17, 1));
	}
	for (int al = 0; al < 2; al++) for (int t = 0; t < 9; t++) for (int b = t; b < 9; b++) for (int o = t; o <= b; o++)
		for (int n = -10; n <= 10; n++) mix(ss_region_animates(al, 9, t, b, o, n));
	mix(ss_snap_rows(0.49999999999999994)); mix(ss_snap_rows(-0.49999999999999994));	/* the last numbers below a half */
	printf("engine %d\n", hash);
}
int main(void)
{
	static char line[65536];
	while (fgets(line, sizeof line, stdin)) {
		int a[7] = { 0 }, n;
		line[strcspn(line, "\n")] = 0;
		if (!line[0] || line[0] == '#') continue;
		char *p = line + 1;
		for (n = 0; line[0] != 'X' && n < 7; n++) { char *q; long v = strtol(p, &q, 10); if (q == p) break; a[n] = (int)v; p = q; }
		switch (line[0]) {
		case 'Z': reset(a[0], a[1], a[2], a[3], a[4], a[5]); break;	/* a new terminal: rows cols alt enabled ms regions */
		case 'T': clocknow = a[0] / 1000.0; break;	/* the time, in us */
		case 'F': smoothscroll_frame(); dump(); break;	/* a frame */
		case 'I': dump(); break;
		case 'S': scrollregion(a[0], a[1], a[2], a[3]); break;	/* top bot orig n */
		case 'M': mode = a[0] ? MODE_SYNC : 0; break;
		case 'A': alt = a[0]; if (alt) scr = 0; break;
		case 'R': rows = a[0]; cols = a[1]; if (scr > histn) scr = histn; break;
		case 'U': if (!alt) kscrollup(&(Arg){ .i = a[0] }); break;
		case 'D': if (!alt) kscrolldown(&(Arg){ .i = a[0] }); break;
		case 'O': output(); break;
		case 'P': printf("pixels %d\n", smoothscroll_pixels(a[0] / 10.0, a[1], a[2])); break;
		case 'L': smoothscroll_release(); break;
		case 'H': smoothscroll_decsclm(a[0]); break;
		case 'Q': smoothscroll_app_mode(a[0]); break;
		case 'W': for (int x = a[1]; x < a[2]; x++) (*rowp(a[0]))[x] = (Glyph){ .u = a[3] + x * a[4], .mode = a[5], .fg = 256, .bg = a[6] }; break;	/* y x0 x1 u step mode bg */
		case 'E': engine(); break;
		case 'X': {	/* the arguments of OSC 2032 after "2032;" */
			char *args[16] = { "2032" };
			n = 1;
			for (p = line + 2; n < 16; ) { args[n++] = p; if (n == 16 || !(p = strchr(p, ';'))) break; *p++ = 0; }
			smoothscroll_app_osc(n, args);
			break;
		}
		}
	}
	return 0;
}
