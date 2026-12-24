/* The C st itself (st.c, vimnav.c, search.c, graphics.c, render/smoothscroll*.c)
 * without its window: bytes and scrolls from a script, a clock set by hand, and
 * a line printed for all that draw() would draw. real/main.cbang is the same for the
 * C! one. */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <limits.h>
#include <locale.h>
#include "st.h"
#include "win.h"
#include "render/smoothscroll.h"

static double nowms_;
int clock_gettime(clockid_t c, struct timespec *t)
{
	long us = (long)llround(nowms_ * 1000);
	t->tv_sec = us / 1000000; t->tv_nsec = us % 1000000 * 1000;
	return 0;
}

/* config.h */
char *utmp, *scroll, *stty_args = "", *vtiden = "\033[?6c", *termname = "st-256color";
wchar_t *worddelimiters = L" ";
int allowaltscreen = 1, allowwindowops;
unsigned int tabspaces = 8, defaultfg = 256, defaultbg = 257, defaultcs = 258;

/* x.c and the rest; more, that do nothing, are in stubs.c */
static unsigned mode = MODE_VISIBLE | MODE_FOCUSED | MODE_ONSCREEN | MODE_NUMLOCK;
static int cursor = 2;
int xismode(unsigned f) { return (mode & f) != 0; }
void xsetmode(int set, unsigned f) { if (set) mode |= f; else mode &= ~f; }
void xresetmode(void) { }
int xgetcursor(void) { return cursor; }
int xsetcursor(int c) { if (c < 0 || c > 7) return 1; cursor = c; return 0; }
int xgpuenabled(void) { return 1; }
int xgraphicsavailable(void) { return 1; }
int xstartdraw(void) { return 1; }
void xfinishdraw(void) { }
void xgetdimensions(int *a, int *b, int *c, int *d) { if (a) *a = 0; if (b) *b = 0; if (c) *c = 10; if (d) *d = 23; }
int xsetcolorname(int i, const char *n) { return 0; }
int xgetcolor(int i, unsigned char *r, unsigned char *g, unsigned char *b) { return 1; }
char *persist_get_altcmd(void) { return NULL; }
char *persist_get_cwd(void) { return NULL; }
int persist_is_ephemeral(void) { return 1; }

static int hashof(Line l, int a, int b)
{
	unsigned h = 5381;
	for (int x = a; x < b; x++) {
		h = (h ^ l[x].u) * 16777619u; h = (h ^ l[x].mode) * 16777619u;
		h = (h ^ l[x].fg) * 16777619u; h = (h ^ l[x].bg) * 16777619u;
	}
	return (int)h;
}
void xdrawline(Line line, int x1, int y, int x2)
{
	printf("line %d %d %d plain %d", y, x1, x2, smoothscroll_plain());
	for (int x = x1; x < x2; ) {
		int end = smoothscroll_segment(y, x, x2), t = 0, e = 0, l = 0, r = 0;
		int on = smoothscroll_clip(x, y, &t, &e, &l, &r);
		if (!on) t = e = l = r = 0;
		printf(" | %d %d shift %d clip %d %d %d %d %d", end, hashof(line, x, end), (int)llround(smoothscroll_shift(x, y) * 1e6), on, t, e, l, r);
		x = end;
	}
	printf("\n");
}
void xdrawcursor(int cx, int cy, Glyph g, int ox, int oy, Glyph og)
{
	printf("cursor %d %d %d %d shift %d was %d %d\n", cx, cy, (int)g.u, cursor, (int)llround(smoothscroll_shift(cx, cy) * 1e6), ox, oy);
}

int main(int argc, char **argv)
{
	static char line[1 << 22], bytes[1 << 21];
	setlocale(LC_CTYPE, "C.UTF-8");	/* for wcwidth() */
	while (fgets(line, sizeof line, stdin)) {
		int a = 0, b = 0, c = 0;
		if (line[0] != 'B') sscanf(line + 1, "%d %d %d", &a, &b, &c);
		switch (line[0]) {
		case 'Z': tnew(b, a); smoothscroll_configure(1, 100, c); break;	/* rows cols regions: only once */
		case 'C': smoothscroll_configure(1, 100, a); break;
		case 'T': nowms_ = a / 1000.0; break;
		case 'B': {
			int n = 0;
			for (char *p = line + 2; p[0] > ' ' && p[1] > ' '; p += 2) { unsigned v; sscanf(p, "%2x", &v); bytes[n++] = (char)v; }
			ttyparse(bytes, n);
			break;
		}
		case 'G': {	/* the file RAW as it is, a bytes at a time; all of it, or the next b pieces */
			static FILE *raw; size_t n;
			if (!raw && !(raw = fopen(getenv("RAW"), "r"))) return 1;
			for (int k = 0; (!b || k < b) && (n = fread(bytes, 1, a, raw)) > 0; k++) ttyparse(bytes, n);
			break;
		}
		case 'U': kscrollup(&(Arg){ .i = a }); break;
		case 'D': kscrolldown(&(Arg){ .i = a }); break;
		case 'P': printf("pixels %d\n", smoothscroll_pixels(a / 10.0, 23, b)); break;
		case 'L': smoothscroll_release(); break;
		case 'R': tresize(b, a); tfulldirt(); break;
		case 'F':
			if (mode & MODE_SYNC) { printf("held\n"); break; }
			printf("frame %d scr %d app %d\n", (int)llround(nowms_), tscrolled(), smoothscroll_app_state());
			draw();
			printf("wait %d full %d view %d\n", (int)llround(smoothscroll_timeout() * 1000), smoothscroll_needs_full(), (int)llround(smoothscroll_view_shift() * 1e6));
			break;
		}
	}
	return 0;
}
