/* What notif.c, sshind.c and cmdline.c draw, for overlay_main.cbang to draw the
 * same: the real files on an X server that only notes places. A script comes in
 * (overlay_cases.py), the rectangles and texts of a frame go out after each line. */
#define _GNU_SOURCE
#include <time.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <X11/Xlib.h>
#include <X11/Xft/Xft.h>
#include "../../../st.h"
#include "../../../vimnav.h"

static long now;
static int ref_clock(int id, struct timespec *t) { t->tv_sec = now / 1000; t->tv_nsec = now % 1000 * 1000000; return 0; }
#define clock_gettime ref_clock
#undef TIMEDIFF
#include "../../../notif.c"
#include "../../../sshind.c"
#include "../../../cmdline.c"

XWindow xw;
TermWindow win;
VimNav vimnav;
Term_cl term;
char *usedfont = "font";
double usedfontsize;
int debug_mode, rows;

typedef struct { int x, y, w, h, bw; unsigned long border; } Win;
static Win wins[64];
static double size;
static int buffers[256], nbuffers;     /* the window each pixmap is for */

FcPattern *FcNameParse(const FcChar8 *s) { return (FcPattern *)1; }
FcBool FcPatternAddDouble(FcPattern *p, const char *o, double d) { size = d; return 1; }
FcBool FcPatternDel(FcPattern *p, const char *o) { return 1; }
void FcPatternDestroy(FcPattern *p) { }
FcBool FcConfigSubstitute(FcConfig *c, FcPattern *p, FcMatchKind k) { return 1; }
FcPattern *FcFontMatch(FcConfig *c, FcPattern *p, FcResult *r) { return p; }
void XftDefaultSubstitute(Display *d, int s, FcPattern *p) { }
XftFont *
XftFontOpenPattern(Display *d, FcPattern *p)
{
	XftFont *f = calloc(1, sizeof *f);
	f->ascent = (int)(size * .8) + 1;
	f->descent = (int)(size * .25) + 1;
	f->max_advance_width = (int)(size * .6) + 1;
	return f;
}
void XftFontClose(Display *d, XftFont *f) { free(f); }
void
XftTextExtentsUtf8(Display *d, XftFont *f, const FcChar8 *s, int n, XGlyphInfo *e)
{
	int i, k = 0;
	for (i = 0; i < n; i++) k += (s[i] & 0xc0) != 0x80;
	e->xOff = k * f->max_advance_width;
}
Bool
XftColorAllocName(Display *d, const Visual *v, Colormap m, const char *name, XftColor *c)
{
	c->pixel = strtol(name + 1, NULL, 16);
	return 1;
}
void XftColorFree(Display *d, Visual *v, Colormap m, XftColor *c) { }
Window
XCreateWindow(Display *d, Window p, int x, int y, unsigned w, unsigned h, unsigned bw, int depth, unsigned class,
    Visual *v, unsigned long mask, XSetWindowAttributes *a)
{
	int i;
	for (i = 1; wins[i].w; i++);
	wins[i] = (Win){ x, y, w, h, bw, a->border_pixel };
	return i;
}
int XDestroyWindow(Display *d, Window w) { wins[w].w = 0; return 1; }
int XMoveWindow(Display *d, Window w, int x, int y) { wins[w].x = x; wins[w].y = y; return 1; }
int XMoveResizeWindow(Display *d, Window w, int x, int y, unsigned W, unsigned H) { wins[w] = (Win){ x, y, W, H, wins[w].bw, wins[w].border }; return 1; }
int XMapRaised(Display *d, Window w) { return 1; }
int XUnmapWindow(Display *d, Window w) { return 1; }
Pixmap XCreatePixmap(Display *d, Drawable w, unsigned W, unsigned H, unsigned depth) { nbuffers = nbuffers % 250 + 1; buffers[nbuffers] = w; return nbuffers; }
int XFreePixmap(Display *d, Pixmap p) { return 1; }
int XDefaultDepth(Display *d, int s) { return 24; }
#undef DefaultDepth
GC XCreateGC(Display *d, Drawable w, unsigned long m, XGCValues *v) { return (GC)1; }
int XFreeGC(Display *d, GC g) { return 1; }
XftDraw *XftDrawCreate(Display *d, Drawable p, Visual *v, Colormap m) { return (XftDraw *)(long)p; }
void XftDrawDestroy(XftDraw *d) { }

/* The buffer's picture goes out when it is copied, its border first. */
static char pic[65536];
static int npic, showing;
void
XftDrawRect(XftDraw *d, const XftColor *c, int x, int y, unsigned w, unsigned h)
{
	Win *o = &wins[buffers[(long)d]];
	npic += sprintf(pic + npic, "rect %d %d %u %u %06lx\n", o->x + o->bw + x, o->y + o->bw + y, w, h, c->pixel);
}
void
XftDrawStringUtf8(XftDraw *d, const XftColor *c, XftFont *f, int x, int y, const FcChar8 *s, int n)
{
	Win *o = &wins[buffers[(long)d]];
	if (n <= 0) return;
	npic += sprintf(pic + npic, "text %d %d %d %06lx ", f->max_advance_width, o->x + o->bw + x, o->y + o->bw + y, c->pixel);
	while (n--) npic += sprintf(pic + npic, "%02x", *s++);
	npic += sprintf(pic + npic, "\n");
}
int
XCopyArea(Display *d, Drawable from, Drawable to, GC g, int x, int y, unsigned w, unsigned h, int X, int Y)
{
	Win *o = &wins[to];
	if (showing) {
		if (o->bw) printf("rect %d %d %d %d %06lx\n", o->x, o->y, o->w + 2 * o->bw, o->h + 2 * o->bw, o->border);
		fputs(pic, stdout);
	}
	pic[npic = 0] = 0;
	return 1;
}

int tisaltscreen(void) { return 0; }
int xdrawrowtop(int y) { return 2 + y * win.ch; }
int xdrawrowbottom(int y) { return 2 + (y + 1) * win.ch; }
void xsetsel(char *s) { free(s); }
void xclipcopy(void) { }
void *xmalloc(size_t n) { return malloc(n); }
void tfulldirt(void) { }
int search_active(void) { return 0; }
void search_clear(void) { }
void search_noh(void) { }
void search_execute(const char *p, int d) { }

static int
unhex(const char *s, char *out)
{
	int n = 0;
	unsigned v;
	while (sscanf(s, "%2x", &v) == 1 && s[0] != '\n') { out[n++] = v; s += 2; }
	out[n] = 0;
	return n;
}

int
main(void)
{
	char line[4096], bytes[2048];
	int a, b, e, n;
	double px;
	struct timespec t;

	while (fgets(line, sizeof line, stdin)) {
		switch (line[0]) {
		case 'z':
			sscanf(line + 1, "%lf %d %d %d %d %d", &usedfontsize, &win.w, &win.h, &win.cw, &win.ch, &term.row);
			sshind_hide(); notif_hide(); cmdline_close();
			if (cl.win) XDestroyWindow(0, cl.win);
			cl.loaded = 0; cmdline_init();
			break;
		case 'g':
			sscanf(line + 1, "%d %d %d", &win.w, &win.h, &term.row);
			sshind_resize(); notif_resize(); cmdline_resize();
			break;
		case 'h': unhex(line + 2, bytes); sshind_hide(); sshind_show(bytes); break;	/* showing twice leaves the first window */
		case 'H': sshind_hide(); break;
		case 'o': unhex(line + 2, bytes); notif_show(bytes); break;
		case 'O': notif_hide(); break;
		case 't': now += atoi(line + 1); ref_clock(0, &t); printf("next %d\n", notif_check_timeout(&t)); break;
		case ':': cmdline_open(); break;
		case 'k':
			sscanf(line + 1, "%x %d %n", &a, &b, &e);
			n = unhex(line + 1 + e, bytes);
			if (cmdline_active()) { cmdline_handle_key(a, b, bytes, n); while (cl.cmd_mode && cl.cursor > 0 && cl.cursor < cl.input_len && (cl.input[cl.cursor] & 0xc0) == 0x80) cl.cursor--; }
			break;
		}
		/* the C moves the notifications only when the next one comes or goes, on
		 * macOS and here they give way to the ssh name at once */
		if (line[0] == 'h' || line[0] == 'H') notif_resize();
		pic[npic = 0] = 0;
		showing = 1; sshind_draw(); notif_draw(); cmdline_draw(); showing = 0;
		printf("end %d %d %d\n", sshind_height(), notif_active(), cmdline_active());
	}
	return 0;
}
