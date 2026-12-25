/* The C's answers for nav_main.cbang: the real st.c, vimnav.c, search.c and
 * cmdline.c, with their calls to the window written down. Reads the script of
 * nav_cases.py, writes the state after every line of it. */
#define _GNU_SOURCE
#include <limits.h>
#include <locale.h>
#include <regex.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <wchar.h>
#include "../../c/tests/mocks.h"
#include "../../c/macos/native.h"

TermWindow win;
extern int debug_mode;
char *utmp, *scroll, *stty_args = "", *vtiden = "\033[?1;2c", *termname = "st-256color";
wchar_t *worddelimiters = L" ";
int allowaltscreen = 1, allowwindowops;
unsigned int tabspaces = 8, defaultfg = 256, defaultbg = 257, defaultcs = 258;

extern void ref_cl(char *), ref_snap(void), ref_update(void);
void *ref_malloc(size_t);
void ref_free(void *);
static char calls[1 << 20];
static int ncalls, image, dump;

static void
call(const char *name, const char *s, size_t n)
{
	static int writing;
	size_t i;

	/* bytes written one after the other are one write */
	if (!ncalls || !writing || strcmp(name, "write"))
		ncalls += sprintf(calls + ncalls, " %s:", name);
	writing = !strcmp(name, "write");
	if (n > 100000) n = 100000;
	for (i = 0; i < n; i++)
		ncalls += sprintf(calls + ncalls, "%02x", (unsigned char)s[i]);
}

/* What goes to the program comes here (-Dwrite=ref_write for st.c). */
ssize_t ref_write(int fd, const void *s, size_t n) { call("write", s, n); return n; }
void xsetsel(char *s) { call("sel", s, strlen(s)); ref_free(s); }
void xsetimage(unsigned char *png, size_t n) { call("image", (char *)png, n); ref_free(png); }
void xclipcopy(void) { call("copy", "", 0); }
void clippaste(const Arg *a) { call(tisvimnav_paste() ? "strippaste" : "paste", "", 0); }
void notif_show(const char *s) { call("notify", s, strlen(s)); }
void sshind_show(const char *s) { call("ssh", s, strlen(s)); }
void sshind_hide(void) { call("sshhide", "", 0); }
int xismode(unsigned int m) { return (win.mode & m) != 0; }
int xdrawrowtop(int y) { return y * 10; }
int xdrawrowbottom(int y) { return y * 10 + 10; }
int graphics_selection_png(int alt, void *f, void *g, void *ctx, unsigned char **png, size_t *n)
{
	if (!image) return 0;
	*png = ref_malloc(4); memcpy(*png, "PNG!", 4); *n = 4;
	return 1;
}

/* The C reads past both ends of a line, as when zsh's cursor is beyond the last
 * column. Here there are zeros, not whatever was there (-Dmalloc=ref_malloc ...). */
#define PAD 8192
void *ref_malloc(size_t n) { return (char *)calloc(1, n + 2 * PAD) + PAD; }
void ref_free(void *p) { if (p) free((char *)p - PAD); }
void *
ref_realloc(void *p, size_t n)
{
	char *q = realloc(p ? (char *)p - PAD : NULL, n + 2 * PAD);
	if (!p) memset(q, 0, PAD);
	memset(q + PAD + n, 0, PAD);
	return q + PAD;
}
char *ref_strdup(const char *s) { return strcpy(ref_malloc(strlen(s) + 1), s); }

/* A pattern that does not compile: search.c goes on using the freed one, which
 * can crash. Here it gets one that matches nothing, and a repaint. */
int
ref_regcomp(regex_t *r, const char *p, int flags)
{
	int e = regcomp(r, p, flags);
	if (e) { regcomp(r, "\001\002", REG_EXTENDED); tfulldirt(); ref_update(); }
	return e;
}


static unsigned h;
static void mix(int v) { h = (h ^ (unsigned)v) * 16777619u; }
static void hash(const char *name) { printf(" %s %08x", name, h); h = 2166136261u; }

static void
state(int n, int line)
{
	static char cl[8192];
	int x, y, a, b;

	printf("%d | nav %d %d,%d old %d,%d saved %d entry %d anchor %d,%d y %d forced %d", line, vimnav.mode,
	    vimnav.x, vimnav.y, vimnav.ox, vimnav.oy, vimnav.savedx, vimnav.scr_at_entry,
	    vimnav.anchor_x, vimnav.anchor_abs_y, vimnav.pending_y, vimnav.forced);
	printf(" zsh %d %d %d %d pend %d %d %d %d %d", vimnav.zsh_cursor, vimnav.zsh_visual, vimnav.zsh_visual_anchor,
	    vimnav.zsh_visual_line, vimnav.pending_textobj, vimnav.pending_find, vimnav.last_find_char,
	    vimnav.last_find_forward, vimnav.pending_g);
	printf(" | term %dx%d scr %d histn %d c %d,%d mode %d", term.col, term.row, term.scr, term.histn, term.c.x, term.c.y, term.mode);
	if (sel.ob.x == -1) printf(" | sel none");
	else printf(" | sel %d %d %d nb %d,%d ne %d,%d ob %d,%d oe %d,%d alt %d", sel.mode, sel.type, sel.snap,
	    sel.nb.x, sel.nb.y, sel.ne.x, sel.ne.y, sel.ob.x, sel.ob.y, sel.oe.x, sel.oe.y, sel.alt);
	vimnav_prompt_line_range(&a, &b);
	printf(" | cur %d prompt %d,%d search %d %d", vimnav_curline_y(), a, b, search_active(), search_has_pattern());
	ref_cl(cl);
	printf(" | %s |", cl);
	h = 2166136261u;
	search_invalidate_cache();
	for (y = 0; y < term.row; y++) {
		Line l = tlineviewline(y);
		for (x = 0; x < term.col; x++) mix(l ? l[x].u : 0);
	}
	hash("text");
	for (y = 0; y < term.row; y++) mix(term.dirty[y]);
	hash("dirty");
	memset(term.dirty, 0, term.row * sizeof(int));
	for (y = 0; y < term.row; y++)
		for (x = 0; x < term.col; x++) mix(selected(x, y));
	hash("selected");
	if (search_active())
		for (y = 0; y < term.row; y++)
			for (x = 0; x < term.col; x++) mix(search_matched(x, y));
	hash("matched");
	printf(" |%s\n", calls);
	calls[ncalls = 0] = 0;
	if (line == dump)
		for (y = 0; y < term.row; y++, fprintf(stderr, "\n"))
			for (x = 0; x < term.col; x++) fprintf(stderr, "%s%lc", search_matched(x, y) ? "*" : "", tlineviewline(y)[x].u ? tlineviewline(y)[x].u : '~');
}

/* As x.c's kpress() */
static void
key(unsigned long k, unsigned int st, const char *text, int n)
{
	/* st.c leaves the cursor and the anchor outside a smaller screen or history, and vimnav.c crashes there */
	if (vimnav.y >= term.row) vimnav.y = term.row - 1;
	if (vimnav.anchor_abs_y >= term.row) vimnav.anchor_abs_y = term.row - 1;
	if (vimnav.anchor_abs_y < -term.histn) vimnav.anchor_abs_y = -term.histn;
	if (cmdline_active()) { cmdline_handle_key(k, st, text, n); ref_snap(); return; }
	if (k == 0xff1b && (st & 1)) {
		if (vimnav.forced) vimnav_exit();
		else if (!tisvimnav()) vimnav_force_enter();
		else { vimnav.forced = 1; tfulldirt(); }
		return;
	}
	/* At the scroll limit the C restores the cursor alone. */
	int before = term.scr, finding = vimnav.pending_find;
	if (tisvimnav() && vimnav_handle_key(k, st)) {
		if (!finding && (st & 4) && (k == 'e' || k == 'y') && term.scr == before) ref_update();
		return;
	}
	call("key", text, n);
}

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
main(int argc, char **argv)
{
	static char line[1 << 21], bytes[1 << 20];
	int i, a, b, c, d, e, n, first = 1, at = 0;

	setvbuf(stdout, NULL, _IOLBF, 0);
	setlocale(LC_CTYPE, "en_US.UTF-8");
	win.cw = win.ch = 10;
	if (argc > 1) dump = atoi(argv[1]);	/* show the screen after this line */
	while (fgets(line, sizeof line, stdin)) {
		i = 0;
		at++;
		switch (line[0]) {
		case 'n':
			sscanf(line + 1, "%d %d", &a, &b);
			if (first) tnew(a, b); else { ttyparse("\033c", 2); tresize(a, b); }
			first = 0; selinit();
			vimnav_exit(); cmdline_close(); search_clear();
			memset(&vimnav, 0, sizeof vimnav);
			break;
		case 'w': n = unhex(line + 2, bytes); ttyparse(bytes, n); break;
		case 'r': sscanf(line + 1, "%d %d", &a, &b);
			/* core's: a selection the smaller other screen has no rows for goes */
			if ((term.mode & MODE_ALTSCREEN) && sel.ob.x != -1 && (sel.ne.y >= b || sel.ob.y >= b || sel.oe.y >= b)) selclear();
			tresize(a, b);
			break;
		case 'i': sscanf(line + 1, "%d", &image); break;
		case 's':
			sscanf(line + 1, "%d %d %d", &a, &b, &c); selstart(a, b, c); break;
		case 'e':
			sscanf(line + 1, "%d %d %d %d", &a, &b, &c, &d); selextend(a, b, c, d); break;
		case 'p': vimnav_paste_done(); break;
		case 'k':
			sscanf(line + 1, "%x %d %n", &a, &b, &e);
			n = unhex(line + 1 + e, bytes);
			key(a, b, bytes, n);
			break;
		}
		/* scrolling under a full scroll and a cancelled search leave it past the end */
		if (term.scr > term.histn) term.scr = term.histn;
		win.w = term.col * 10; win.h = term.row * 10;
		state(n, at);
	}
	return 0;
}
