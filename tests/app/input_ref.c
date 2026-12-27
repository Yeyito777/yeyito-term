/* The C st's own key and mouse code, x.c as it is, fed events from a file. What
 * it sends and calls goes to stdout, one line each. See input_cases.py for the
 * events; input_test.cbang prints the same for the C!. */
#include <time.h>
static double testclock;
static int testgettime(int id, struct timespec *t)
{
	(void)id;
	t->tv_sec = (time_t)(testclock / 1000);
	t->tv_nsec = (long)((testclock - t->tv_sec * 1000.0) * 1e6);
	return 0;
}
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/Xatom.h>
#include <X11/XKBlib.h>
#include <X11/Xft/Xft.h>
static int typed[16];
static KeySym typedsym;
static int typedlen, pointerx, pointery;
static int testlookup(XKeyEvent *e, char *buf, int size, KeySym *sym, void *status)
{
	(void)e; (void)size; (void)status;
	for (int i = 0; i < typedlen; i++) buf[i] = typed[i];
	*sym = typedsym;
	return typedlen;
}
static int testconvert(Atom selection);
#define clock_gettime testgettime
#define XLookupString testlookup
#define XQueryPointer(d, w, r, c, rx, ry, x, y, m) (*(x) = pointerx, *(y) = pointery, 1)
#define XSetSelectionOwner(d, a, w, t) 0
#define XGetSelectionOwner(d, a) (xw.win)
#define XConvertSelection(d, s, t, p, w, tm) testconvert(s)
#define XInternAtom(d, n, o) 999
#define XGetWMHints(d, w) NULL
#define XAllocWMHints() NULL
#define main st_main
#include "x.c"
char *base64dec(const char *);
#undef main

static int altscreen, nav, navtakes, line_open;
static double viewshift;

static int testconvert(Atom selection)
{
	printf("5522 %d\n", selection == XA_PRIMARY);
	return 0;
}
void __wrap_ttywrite(const char *s, size_t n, int echo)
{
	printf("write %d ", echo);
	for (size_t i = 0; i < n; i++) printf("%02x", (unsigned char)s[i]);
	printf("\n");
}
int __wrap_tisaltscreen(void) { return altscreen; }
int __wrap_tisvimnav(void) { return nav; }
int __wrap_vimnav_handle_key(ulong k, uint state) { printf("nav %lu %u\n", k, state); return navtakes; }
void __wrap_vimnav_exit(void) { printf("nav exit\n"); }
void __wrap_vimnav_force_enter(void) { printf("nav enter\n"); }
void __wrap_tfulldirt(void) { }
int __wrap_cmdline_active(void) { return line_open; }
int __wrap_cmdline_handle_key(KeySym k, uint state, const char *buf, int len) { printf("line %lu %u %d\n", k, state, len); return 1; }
double __wrap_smoothscroll_view_shift(void) { return viewshift; }
void __wrap_selstart(int c, int r, int snap) { printf("selstart %d %d %d\n", c, r, snap); }
void __wrap_selextend(int c, int r, int type, int done) { printf("selextend %d %d %d %d\n", c, r, type, done); }
char *__wrap_getsel(void) { return NULL; }
unsigned char *__wrap_getselimage(size_t *n) { *n = 0; return NULL; }

static void t_up(const Arg *a) { printf("up %d\n", a->i); }
static void t_down(const Arg *a) { printf("down %d\n", a->i); }
void __wrap_kscrollup(const Arg *a) { t_up(a); }
void __wrap_kscrolldown(const Arg *a) { t_down(a); }
static void t_break(const Arg *a) { (void)a; printf("break\n"); }
static void t_printer(const Arg *a) { (void)a; printf("printer\n"); }
static void t_screen(const Arg *a) { (void)a; printf("printscreen\n"); }
static void t_sel(const Arg *a) { (void)a; printf("printsel\n"); }
static void t_zoom(const Arg *a) { printf("zoom %d\n", (int)a->f); }
static void t_zoomreset(const Arg *a) { (void)a; printf("zoomreset\n"); }
static void t_copy(const Arg *a) { (void)a; printf("copy\n"); }
static void t_paste(const Arg *a) { (void)a; printf("paste\n"); }
static void t_selpaste(const Arg *a) { (void)a; printf("selpaste\n"); }

typedef void (*Func)(const Arg *);
static Func log_of(Func f)
{
	return f == sendbreak ? t_break : f == toggleprinter ? t_printer : f == printscreen ? t_screen :
	    f == printsel ? t_sel : f == zoom ? t_zoom : f == zoomreset ? t_zoomreset : f == clipcopy ? t_copy :
	    f == clippaste ? t_paste : f == selpaste ? t_selpaste : f;
}

/* The cases of clip_cases.py. */
static int clipcases(const char *path)
{
	char *one = base64dec("YQ=="), *two = base64dec("YWI=");
	if (strcmp(one, "a") || strcmp(two, "ab")) {
		fprintf(stderr, "OSC 52 reference decoded the padding as data\n");
		return 1;
	}
	free(one);
	free(two);
	FILE *f = fopen(path, "rb");
	int kind;
	while ((kind = fgetc(f)) != EOF) {
		char *part[3];
		int n[3];
		for (int i = 0; i < 3; i++) {
			if (fread(&n[i], 4, 1, f) != 1) return 1;
			part[i] = calloc(1, n[i] + 1);
			if (fread(part[i], 1, n[i], f) != (size_t)n[i]) return 1;
		}
		if (kind == 'P') {
			Clip5522Request r;
			if (!clip5522_parse_read(part[0], part[1], &r)) { printf("bad\n"); }
			else {
				printf("read %d %d %d", r.primary, r.paste_event_name, r.password && !strcmp(r.password, "QUJDREVGR0hJSktMTU5PUFFSU1RVVldY"));
				for (size_t i = 0; i < r.nmimes; i++) printf(" %s", r.mimes[i]);
				printf("\n");
				clip5522_request_free(&r);
			}
		} else if (kind == 'D') {
			clip5522_status(clip5522_write, NULL, "OK", n[1] & 1, n[2] ? part[2] : NULL);
			clip5522_data(clip5522_write, NULL, part[0], (unsigned char *)part[1], n[1], n[2] ? part[2] : NULL);
		} else {
			char *text = base64dec(part[0]);
			__wrap_ttywrite(text, strlen(text), 0);
			free(text);
		}
		for (int i = 0; i < 3; i++) free(part[i]);
	}
	return 0;
}

int main(int argc, char **argv)
{
	if (argc > 2) return clipcases(argv[2]);
	FILE *f = fopen(argv[1], "rb");
	int r[16];
	for (size_t i = 0; i < LEN(shortcuts); i++) shortcuts[i].func = log_of(shortcuts[i].func);
	for (size_t i = 0; i < LEN(mshortcuts); i++) mshortcuts[i].func = log_of(mshortcuts[i].func);
	gpu.active = 1;
	ignoremod |= LockMask;		/* the C! is not put off by caps lock */
	for (int at = 0; fread(r, sizeof(r), 1, f) == 1; at++) {
		XEvent e = {0};
		printf("# %d\n", at);
		if (r[0] == 0) {	/* the window */
			win.w = r[1]; win.h = r[2]; win.tw = r[3]; win.th = r[4]; win.cw = r[5]; win.ch = r[6]; borderpx = r[7];
			continue;
		}
		win.mode = r[1];
		altscreen = r[2] & 1; nav = r[2] >> 1 & 1; vimnav.forced = r[2] >> 2 & 1; navtakes = r[2] >> 3 & 1; line_open = r[2] >> 4 & 1;
		e.xbutton.state = r[4]; e.xbutton.button = r[3]; e.xbutton.x = r[5]; e.xbutton.y = r[6];
		viewshift = r[7] / 1000.0;
		testclock = r[8] + 1e7;
		pointerx = r[5]; pointery = r[6];
		if (r[0] <= 2) {
			e.xkey.state = r[4];
			typedsym = r[3];
			typedlen = r[9];
			for (int i = 0; i < 6; i++) typed[i] = r[10 + i];
		}
		clip5522_transfer.operation = CLIP5522_IDLE;
		switch (r[0]) {
		case 1: kpress(&e); break;
		case 2: krelease(&e); break;
		case 3: e.type = ButtonPress; bpress(&e); break;
		case 4: e.type = ButtonRelease; brelease(&e); break;
		case 5: e.type = MotionNotify; bmotion(&e); break;
		case 6: modifierchange(r[4]); break;
		case 7: e.type = r[3] ? FocusIn : FocusOut; focus(&e); printf("focused %d\n", !!IS_SET(MODE_FOCUSED)); break;
		}
	}
	return 0;
}
