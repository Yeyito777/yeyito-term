/* See LICENSE for license details. */
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pwd.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>
#include <sys/ioctl.h>
#include <sys/select.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#include <wchar.h>

#include "st.h"
#include "graphics.h"
#include "persist.h"
#include "win.h"
#include "vimnav.h"
#include "render/smoothscroll.h"

#ifdef ST_NATIVE_MACOS
#include "macos/emoji.h"
#include "macos/pty.h"
#endif

/* X11 modifier masks (from X11/X.h) */
#define ShiftMask   (1<<0)
#define ControlMask (1<<2)
#define Mod1Mask    (1<<3)
#define Mod4Mask    (1<<6)

#if   defined(__linux)
 #include <pty.h>
#elif defined(__OpenBSD__) || defined(__NetBSD__) || defined(__APPLE__)
 #include <util.h>
#elif defined(__FreeBSD__) || defined(__DragonFly__)
 #include <libutil.h>
#endif

/* Arbitrary sizes */
#define UTF_INVALID   0xFFFD
#define UTF_SIZ       4
#define ESC_BUF_SIZ   (128*UTF_SIZ)
#define ESC_ARG_SIZ   16
#define STR_BUF_SIZ   ESC_BUF_SIZ
#define STR_ARG_SIZ   ESC_ARG_SIZ
#define HISTSIZE      (1 << 15) 

/* macros */
#define IS_SET(flag)		((term.mode & (flag)) != 0)
#define ISCONTROLC0(c)		(BETWEEN(c, 0, 0x1f) || (c) == 0x7f)
#define ISCONTROLC1(c)		(BETWEEN(c, 0x80, 0x9f))
#define ISCONTROL(c)		(ISCONTROLC0(c) || ISCONTROLC1(c))
#define ISDELIM(u)		(u && wcschr(worddelimiters, u))
#define likely(x)		__builtin_expect(!!(x), 1)
#define unlikely(x)		__builtin_expect(!!(x), 0)
#define TLINE(y)		((y) < term.scr ? term.hist[((y) + term.histi - \
				term.scr + HISTSIZE + 1) % HISTSIZE] : \
				term.line[(y) - term.scr])

enum term_mode {
	MODE_WRAP        = 1 << 0,
	MODE_INSERT      = 1 << 1,
	MODE_ALTSCREEN   = 1 << 2,
	MODE_CRLF        = 1 << 3,
	MODE_ECHO        = 1 << 4,
	MODE_PRINT       = 1 << 5,
	MODE_UTF8        = 1 << 6,
};

enum cursor_movement {
	CURSOR_SAVE,
	CURSOR_LOAD
};

enum cursor_state {
	CURSOR_DEFAULT  = 0,
	CURSOR_WRAPNEXT = 1,
	CURSOR_ORIGIN   = 2
};

enum charset {
	CS_GRAPHIC0,
	CS_GRAPHIC1,
	CS_UK,
	CS_USA,
	CS_MULTI,
	CS_GER,
	CS_FIN
};

enum escape_state {
	ESC_START      = 1,
	ESC_CSI        = 2,
	ESC_STR        = 4,  /* DCS, OSC, PM, APC */
	ESC_ALTCHARSET = 8,
	ESC_STR_END    = 16, /* a final string was encountered */
	ESC_TEST       = 32, /* Enter in test mode */
	ESC_UTF8       = 64,
	ESC_STR_IGNORE = 128, /* discard an oversized control string through ST */
};

typedef struct {
	Glyph attr; /* current char attributes */
	int x;
	int y;
	char state;
} TCursor;

typedef struct {
	int mode;
	int type;
	int snap;
	/*
	 * Selection variables:
	 * nb – normalized coordinates of the beginning of the selection
	 * ne – normalized coordinates of the end of the selection
	 * ob – original coordinates of the beginning of the selection
	 * oe – original coordinates of the end of the selection
	 */
	struct {
		int x, y;
	} nb, ne, ob, oe;

	int alt;
} Selection;

/* Internal representation of the screen */
typedef struct {
	int row;      /* nb row */
	int col;      /* nb col */
	int maxcol;   /* maximum nb col */
	Line *line;   /* screen */
	Line *alt;    /* alternate screen */
	Line hist[HISTSIZE]; /* history buffer */
	int histi;    /* history index */
	int scr;      /* scroll back */
	int *dirty;   /* dirtyness of lines */
	TCursor c;    /* cursor */
	int ocx;      /* old cursor col */
	int ocy;      /* old cursor row */
	int top;      /* top    scroll limit */
	int bot;      /* bottom scroll limit */
	int mode;     /* terminal mode flags */
	int esc;      /* escape state flags */
	char trantbl[4]; /* charset table translation */
	int charset;  /* current charset */
	int icharset; /* selected charset for sequence */
	int *tabs;
	Rune lastc;   /* last printed char outside of sequence, 0 if control */
	int histn;    /* number of valid history lines (at end for ABI compat) */
} Term;

/* CSI Escape sequence structs */
/* ESC '[' [[ [<priv>] <arg> [;]] <mode> [<mode>]] */
typedef struct {
	char buf[ESC_BUF_SIZ]; /* raw string */
	size_t len;            /* raw string length */
	char priv;
	int arg[ESC_ARG_SIZ];
	int narg;              /* nb of args */
	char mode[2];
} CSIEscape;

/* STR Escape sequence structs */
/* ESC type [[ [<priv>] <arg> [;]] <mode>] ESC '\' */
typedef struct {
	char type;             /* ESC type ... */
	char *buf;             /* allocated raw string */
	size_t siz;            /* allocation size */
	size_t len;            /* raw string length */
	char *args[STR_ARG_SIZ];
	int narg;              /* nb of args */
} STREscape;

static void execsh(char *, char **);
static void stty(char **);
static void sigchld(int);
static void ttywriteraw(const char *, size_t);
static int ttyroom(size_t);

static void csidump(void);
static void csihandle(void);
static void csiparse(void);
static void csireset(void);
static void osc_color_response(int, int, int);
static void osc5522_error(void);
static int eschandle(uchar);
static void strdump(void);
static void strhandle(void);
static void strparse(void);
static void strreset(void);

static void tprinter(char *, size_t);
static void tdumpsel(void);
static void tdumpline(int);
static void tdump(void);
static void tclearregion(int, int, int, int);
static void tcursor(int);
static void tdeletechar(int);
static void tdeleteline(int);
static void tinsertblank(int);
static void tinsertblankline(int);
int tlinelen(int);
static void tmoveto(int, int);
static void tmoveato(int, int);
static void tnewline(int);
static void tputtab(int);
static void tputc(Rune);
static void treset(void);
static void tscrollup(int, int, int);
static void tscrolldown(int, int, int);
static void tsetattr(const int *, int);
static void tsetchar(Rune, const Glyph *, int, int);
static void tsetscroll(int, int);
static void tswapscreen(void);
static void tsetmode(int, int, const int *, int);
static int tfastcursorop(const char *, int, int *);
static int tfastcsi(const char *, int, int *);
static int tputcfastascii(uchar);
static int twrite(const char *, int, int);
void tfulldirt(void);
static void tcontrolcode(uchar );
static void tdectest(char );
static void tdefutf8(char);
static int32_t tdefcolor(const int *, int *, int);
static void tdeftran(char);
static void tstrsequence(uchar);
static void tgraphicscursor(int, int);
static int tlineviewrowslow(Line, int);
static Line newlineblank(int);

static void drawregion(int, int, int, int);

static void selnormalize(void);
static void selscroll(int, int);
static void selsnap(int *, int *, int);

static size_t utf8decode(const char *, Rune *, size_t);
static Rune utf8decodebyte(char, size_t *);
static char utf8encodebyte(Rune, size_t);
static size_t utf8validate(Rune *, size_t);

static char *base64dec(const char *);
static char base64dec_getc(const char **);

static ssize_t xwrite(int, const char *, size_t);

/* Globals */
Term term;       /* non-static for vimnav.c access */
Selection sel;   /* non-static for vimnav.c access */
int debug_mode = 0;
static CSIEscape csiescseq;
static STREscape strescseq;
static int iofd = 1;
static int cmdfd;
static pid_t pid;
static volatile sig_atomic_t childexited;

typedef struct {
	Line line;
	int row;
} LineViewEntry;

static LineViewEntry *lineview;
static size_t lineviewcap;
static int lineviewalt;

static const uchar utfbyte[UTF_SIZ + 1] = {0x80,    0, 0xC0, 0xE0, 0xF0};
static const uchar utfmask[UTF_SIZ + 1] = {0xC0, 0x80, 0xE0, 0xF0, 0xF8};
static const Rune utfmin[UTF_SIZ + 1] = {       0,    0,  0x80,  0x800,  0x10000};
static const Rune utfmax[UTF_SIZ + 1] = {0x10FFFF, 0x7F, 0x7FF, 0xFFFF, 0x10FFFF};

ssize_t
xwrite(int fd, const char *s, size_t len)
{
	size_t aux = len;
	ssize_t r;

	while (len > 0) {
		r = write(fd, s, len);
		if (r < 0)
			return r;
		len -= r;
		s += r;
	}

	return aux;
}

void *
xmalloc(size_t len)
{
	void *p;

	if (!(p = malloc(len)))
		die("malloc: %s\n", strerror(errno));

	return p;
}

void *
xrealloc(void *p, size_t len)
{
	if ((p = realloc(p, len)) == NULL)
		die("realloc: %s\n", strerror(errno));

	return p;
}

char *
xstrdup(const char *s)
{
	char *p;

	if ((p = strdup(s)) == NULL)
		die("strdup: %s\n", strerror(errno));

	return p;
}

size_t
utf8decode(const char *c, Rune *u, size_t clen)
{
	size_t i, j, len, type;
	Rune udecoded;

	*u = UTF_INVALID;
	if (!clen)
		return 0;
	udecoded = utf8decodebyte(c[0], &len);
	if (!BETWEEN(len, 1, UTF_SIZ))
		return 1;
	for (i = 1, j = 1; i < clen && j < len; ++i, ++j) {
		udecoded = (udecoded << 6) | utf8decodebyte(c[i], &type);
		if (type != 0)
			return j;
	}
	if (j < len)
		return 0;
	*u = udecoded;
	utf8validate(u, len);

	return len;
}

Rune
utf8decodebyte(char c, size_t *i)
{
	for (*i = 0; *i < LEN(utfmask); ++(*i))
		if (((uchar)c & utfmask[*i]) == utfbyte[*i])
			return (uchar)c & ~utfmask[*i];

	return 0;
}

size_t
utf8encode(Rune u, char *c)
{
	size_t len, i;

	len = utf8validate(&u, 0);
	if (len > UTF_SIZ)
		return 0;

	for (i = len - 1; i != 0; --i) {
		c[i] = utf8encodebyte(u, 0);
		u >>= 6;
	}
	c[0] = utf8encodebyte(u, len);

	return len;
}

char
utf8encodebyte(Rune u, size_t i)
{
	return utfbyte[i] | (u & ~utfmask[i]);
}

size_t
utf8validate(Rune *u, size_t i)
{
	if (!BETWEEN(*u, utfmin[i], utfmax[i]) || BETWEEN(*u, 0xD800, 0xDFFF))
		*u = UTF_INVALID;
	for (i = 1; *u > utfmax[i]; ++i)
		;

	return i;
}

char
base64dec_getc(const char **src)
{
	while (**src && !isprint((unsigned char)**src))
		(*src)++;
	return **src ? *((*src)++) : '=';  /* emulate padding if string ends */
}

char *
base64dec(const char *src)
{
	size_t in_len = strlen(src);
	char *result, *dst;
	static const char base64_digits[256] = {
		[43] = 62, 0, 0, 0, 63, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61,
		0, 0, 0, -1, 0, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12,
		13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 0, 0, 0, 0,
		0, 0, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39,
		40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51
	};

	if (in_len % 4)
		in_len += 4 - (in_len % 4);
	result = dst = xmalloc(in_len / 4 * 3 + 1);
	while (*src) {
		int a = base64_digits[(unsigned char) base64dec_getc(&src)];
		int b = base64_digits[(unsigned char) base64dec_getc(&src)];
		int c = base64_digits[(unsigned char) base64dec_getc(&src)];
		int d = base64_digits[(unsigned char) base64dec_getc(&src)];

		/* invalid input. 'a' can be -1, e.g. if src is "\n" (c-str) */
		if (a == -1 || b == -1)
			break;

		*dst++ = (a << 2) | ((b & 0x30) >> 4);
		if (c == -1)
			break;
		*dst++ = ((b & 0x0f) << 4) | ((c & 0x3c) >> 2);
		if (d == -1)
			break;
		*dst++ = ((c & 0x03) << 6) | d;
	}
	*dst = '\0';
	return result;
}

void
selinit(void)
{
	sel.mode = SEL_IDLE;
	sel.snap = 0;
	sel.ob.x = -1;
}

int
tlinelen(int y)
{
	int i = term.col;

	if (TLINE(y)[i - 1].mode & ATTR_WRAP)
		return i;

	while (i > 0 && TLINE(y)[i - 1].u == ' ')
		--i;

	return i;
}

int
tcol(void)
{
	return term.col;
}

int
trow(void)
{
	return term.row;
}

void
selstart(int col, int row, int snap)
{
	selclear();
	sel.mode = SEL_EMPTY;
	sel.type = SEL_REGULAR;
	sel.alt = IS_SET(MODE_ALTSCREEN);
	sel.snap = snap;
	sel.oe.x = sel.ob.x = col;
	sel.oe.y = sel.ob.y = row;
	selnormalize();

	if (sel.snap != 0)
		sel.mode = SEL_READY;
	tsetdirt(sel.nb.y, sel.ne.y);
}

void
selextend(int col, int row, int type, int done)
{
	int oldey, oldex, oldsby, oldsey, oldtype;

	if (sel.mode == SEL_IDLE)
		return;
	if (done && sel.mode == SEL_EMPTY) {
		selclear();
		return;
	}

	oldey = sel.oe.y;
	oldex = sel.oe.x;
	oldsby = sel.nb.y;
	oldsey = sel.ne.y;
	oldtype = sel.type;

	sel.oe.x = col;
	sel.oe.y = row;
	selnormalize();
	sel.type = type;

	if (oldey != sel.oe.y || oldex != sel.oe.x || oldtype != sel.type || sel.mode == SEL_EMPTY)
		tsetdirt(MIN(sel.nb.y, oldsby), MAX(sel.ne.y, oldsey));

	sel.mode = done ? SEL_IDLE : SEL_READY;
}

void
selnormalize(void)
{
	int i;

	if (sel.type == SEL_REGULAR && sel.ob.y != sel.oe.y) {
		sel.nb.x = sel.ob.y < sel.oe.y ? sel.ob.x : sel.oe.x;
		sel.ne.x = sel.ob.y < sel.oe.y ? sel.oe.x : sel.ob.x;
	} else {
		sel.nb.x = MIN(sel.ob.x, sel.oe.x);
		sel.ne.x = MAX(sel.ob.x, sel.oe.x);
	}
	sel.nb.y = MIN(sel.ob.y, sel.oe.y);
	sel.ne.y = MAX(sel.ob.y, sel.oe.y);

	selsnap(&sel.nb.x, &sel.nb.y, -1);
	selsnap(&sel.ne.x, &sel.ne.y, +1);

	/* expand selection over line breaks */
	if (sel.type == SEL_RECTANGULAR)
		return;
	i = tlinelen(sel.nb.y);
	if (i < sel.nb.x)
		sel.nb.x = i;
	if (tlinelen(sel.ne.y) <= sel.ne.x)
		sel.ne.x = term.col - 1;
}

int
selected(int x, int y)
{
	int maxcol;
	int linelen;

	if (sel.mode == SEL_EMPTY || sel.ob.x == -1 ||
			sel.alt != IS_SET(MODE_ALTSCREEN))
		return 0;

	if (sel.type == SEL_RECTANGULAR)
		return BETWEEN(y, sel.nb.y, sel.ne.y)
		    && BETWEEN(x, sel.nb.x, sel.ne.x);

	if (!BETWEEN(y, sel.nb.y, sel.ne.y))
		return 0;

	/* Don't let selection highlight extend into the virtual padding.
	 * For vim nav mode, allow at least column 0 for empty lines (like nvim
	 * highlighting the virtual newline), but don't extend beyond content. */
	linelen = tlinelen(y);
	maxcol = tisvimnav() ? MAX(linelen, 1) : MIN(linelen + 1, term.col);
	if (x >= maxcol)
		return 0;
	/* A blank row through an image that copies as text has no virtual
	 * newline cell: the image highlights as one unit (see getsel). */
	if (linelen == 0 && graphics_placement_count() &&
	    graphics_row_has_text_object(sel.alt, y, tlineviewrowslow))
		return 0;

	return (y != sel.nb.y || x >= sel.nb.x)
	    && (y != sel.ne.y || x <= sel.ne.x);
}

/* Images occupy a rectangle of cells but behave as one atomic object.  Unlike
 * selected(), this intentionally does not clip against glyph line length:
 * image-only rows are virtual terminal content and a line-wise selection must
 * be able to touch them even when every underlying glyph is blank. */
int
selectedregion(int x, int y, int width, int height)
{
	int first, last, row, left, right;

	if (width <= 0 || height <= 0 || sel.mode == SEL_EMPTY ||
	    sel.ob.x == -1 || sel.alt != IS_SET(MODE_ALTSCREEN))
		return 0;
	first = MAX(y, sel.nb.y);
	last = MIN(y + height - 1, sel.ne.y);
	if (first > last)
		return 0;
	if (sel.type == SEL_RECTANGULAR)
		return x <= sel.ne.x && x + width - 1 >= sel.nb.x;

	for (row = first; row <= last; row++) {
		left = row == sel.nb.y ? sel.nb.x : 0;
		right = row == sel.ne.y ? sel.ne.x : term.col - 1;
		if (x <= right && x + width - 1 >= left)
			return 1;
	}
	return 0;
}

int
selection_active(void)
{
	return sel.mode != SEL_EMPTY && sel.ob.x != -1 &&
	       sel.alt == IS_SET(MODE_ALTSCREEN);
}

void
selsnap(int *x, int *y, int direction)
{
	int newx, newy, xt, yt;
	int delim, prevdelim;
	const Glyph *gp, *prevgp;

	switch (sel.snap) {
	case SNAP_WORD:
		/*
		 * Snap around if the word wraps around at the end or
		 * beginning of a line.
		 */
		prevgp = &TLINE(*y)[*x];
		prevdelim = ISDELIM(prevgp->u);
		for (;;) {
			newx = *x + direction;
			newy = *y;
			if (!BETWEEN(newx, 0, term.col - 1)) {
				newy += direction;
				newx = (newx + term.col) % term.col;
				if (!BETWEEN(newy, 0, term.row - 1))
					break;

				if (direction > 0)
					yt = *y, xt = *x;
				else
					yt = newy, xt = newx;
				if (!(TLINE(yt)[xt].mode & ATTR_WRAP))
					break;
			}

			if (newx >= tlinelen(newy))
				break;

			gp = &TLINE(newy)[newx];
			delim = ISDELIM(gp->u);
			if (!(gp->mode & ATTR_WDUMMY) && (delim != prevdelim
					|| (delim && gp->u != prevgp->u)))
				break;

			*x = newx;
			*y = newy;
			prevgp = gp;
			prevdelim = delim;
		}
		break;
	case SNAP_LINE:
		/*
		 * Snap around if the the previous line or the current one
		 * has set ATTR_WRAP at its end. Then the whole next or
		 * previous line will be selected.
		 */
		*x = (direction < 0) ? 0 : term.col - 1;
		if (direction < 0) {
			for (; *y > 0; *y += direction) {
				if (!(TLINE(*y-1)[term.col-1].mode
						& ATTR_WRAP)) {
					break;
				}
			}
		} else if (direction > 0) {
			for (; *y < term.row-1; *y += direction) {
				if (!(TLINE(*y)[term.col-1].mode
						& ATTR_WRAP)) {
					break;
				}
			}
		}
		break;
	}
}

/* A placed image that copies as text and that the selection touches. */
typedef struct {
	GraphicsTextObject object;
	int copied;
} SelTextObject;

static SelTextObject *
seltextobject(SelTextObject *objects, size_t count, int x, int y)
{
	for (size_t i = 0; i < count; i++) {
		const GraphicsTextObject *o = &objects[i].object;
		if (BETWEEN(y, o->row, o->row + o->rows - 1) &&
		    BETWEEN(x, o->column, o->column + o->columns - 1))
			return &objects[i];
	}
	return NULL;
}

/* Append a text object's text once.  Blanks before it on its row are layout
 * (an indent or centring), not content, so they are dropped. */
static char *
seltextappend(char *ptr, char *rowstart, SelTextObject *object)
{
	size_t length = strlen(object->object.text);
	char *p;

	object->copied = 1;
	for (p = rowstart; p < ptr && *p == ' '; p++)
		;
	if (p == ptr)
		ptr = rowstart;
	memcpy(ptr, object->object.text, length);
	return ptr + length;
}

char *
getsel(void)
{
	char *str, *ptr, *rowstart, *textend;
	int y, x, bufsize, lastx, linelen, firstx, scanend, objectrow;
	const Glyph *gp, *last;
	SelTextObject *objects = NULL, *object;
	GraphicsTextObject *found = NULL;
	size_t i, count = 0, nfound, textbytes = 0;

	if (sel.ob.x == -1)
		return NULL;

	/* Images that carry selection text are atomic, like one glyph: touching
	 * any of their cells copies their whole text, once, and their cells'
	 * own contents are never copied. */
	if (graphics_placement_count()) {
		found = xmalloc(graphics_placement_count() * sizeof(*found));
		nfound = graphics_text_objects(IS_SET(MODE_ALTSCREEN),
		    tlineviewrowslow, found, graphics_placement_count());
		objects = xmalloc((nfound ? nfound : 1) * sizeof(*objects));
		for (i = 0; i < nfound; i++) {
			if (!selectedregion(found[i].column, found[i].row,
			    found[i].columns, found[i].rows))
				continue;
			objects[count++] = (SelTextObject){found[i], 0};
			textbytes += strlen(found[i].text);
		}
		free(found);
	}

	bufsize = (term.col+1) * (sel.ne.y-sel.nb.y+1) * UTF_SIZ + textbytes;
	ptr = str = xmalloc(bufsize);

	/* append every set & selected glyph to the selection */
	for (y = sel.nb.y; y <= sel.ne.y; y++) {
		linelen = tlinelen(y);
		objectrow = 0;
		for (i = 0; i < count; i++)
			if (BETWEEN(y, objects[i].object.row,
			    objects[i].object.row + objects[i].object.rows - 1))
				objectrow = 1;
		if (linelen == 0 && !objectrow) {
			*ptr++ = '\n';
			continue;
		}

		if (sel.type == SEL_RECTANGULAR) {
			firstx = sel.nb.x;
			lastx = sel.ne.x;
		} else {
			firstx = sel.nb.y == y ? sel.nb.x : 0;
			lastx = (sel.ne.y == y) ? sel.ne.x : term.col-1;
		}

		if (!objectrow) {
			gp = &TLINE(y)[firstx];
			last = &TLINE(y)[MIN(lastx, linelen-1)];
			while (last >= gp && last->u == ' ')
				--last;

			for ( ; gp <= last; ++gp) {
				if (gp->mode & ATTR_WDUMMY)
					continue;

				ptr += utf8encode(gp->u, ptr);
			}

			/*
			 * Copy and pasting of line endings is inconsistent
			 * in the inconsistent terminal and GUI world.
			 * The best solution seems like to produce '\n' when
			 * something is copied from st and convert '\n' to
			 * '\r', when something to be pasted is received by
			 * st.
			 * FIXME: Fix the computer world.
			 */
			if ((y < sel.ne.y || lastx >= linelen) &&
			    (last < TLINE(y) || !(last->mode & ATTR_WRAP) ||
			     sel.type == SEL_RECTANGULAR))
				*ptr++ = '\n';
			continue;
		}

		/* A row through text objects: objects left of where the selection
		 * starts on this row come first, then the selected cells in order,
		 * each object's text standing in for its cells. */
		rowstart = textend = ptr;
		for (x = 0; x < firstx; x++) {
			object = seltextobject(objects, count, x, y);
			if (object && !object->copied)
				ptr = textend = seltextappend(ptr, rowstart, object);
		}
		scanend = MIN(lastx, linelen - 1);
		for (i = 0; i < count; i++)
			if (!objects[i].copied && BETWEEN(y, objects[i].object.row,
			    objects[i].object.row + objects[i].object.rows - 1))
				scanend = MAX(scanend, MIN(objects[i].object.column, term.col - 1));
		for (x = firstx; x <= scanend; x++) {
			object = seltextobject(objects, count, x, y);
			if (object) {
				if (!object->copied)
					ptr = textend = seltextappend(ptr, rowstart, object);
				continue;
			}
			gp = &TLINE(y)[x];
			if (!(gp->mode & ATTR_WDUMMY) && x <= lastx)
				ptr += utf8encode(gp->u, ptr);
		}
		while (ptr > textend && ptr[-1] == ' ')
			--ptr;
		/* A row holding only the rest of an already copied object adds
		 * nothing, not even a line break. */
		if (ptr == rowstart)
			continue;
		if ((y < sel.ne.y || lastx >= linelen) &&
		    (!(TLINE(y)[term.col - 1].mode & ATTR_WRAP) ||
		    sel.type == SEL_RECTANGULAR))
			*ptr++ = '\n';
	}
	*ptr = 0;
	free(objects);
	return str;
}

static int
selectedregion_callback(int x, int y, int width, int height, void *context)
{
	(void)context;
	return selectedregion(x, y, width, height);
}

unsigned char *
getselimage(size_t *length)
{
	unsigned char *png = NULL;
	size_t png_length = 0;

	if (length)
		*length = 0;
	if (!length || !selection_active())
		return NULL;
	if (!graphics_selection_png(IS_SET(MODE_ALTSCREEN), tlineviewrowslow,
	    selectedregion_callback, NULL, &png, &png_length))
		return NULL;
	*length = png_length;
	return png;
}

void
selclear(void)
{
	if (sel.ob.x == -1)
		return;
	sel.mode = SEL_IDLE;
	sel.ob.x = -1;
	tsetdirt(sel.nb.y, sel.ne.y);
}

void
die(const char *errstr, ...)
{
	va_list ap;

	va_start(ap, errstr);
	vfprintf(stderr, errstr, ap);
	va_end(ap);
	persist_save();
	exit(1);
}

void
execsh(char *cmd, char **args)
{
	char *sh, *prog, *arg;
	char *eph_args[4];
	const struct passwd *pw;

	errno = 0;
	if ((pw = getpwuid(getuid())) == NULL) {
		if (errno)
			die("getpwuid: %s\n", strerror(errno));
		else
			die("who are you?\n");
	}

	if ((sh = getenv("SHELL")) == NULL)
		sh = (pw->pw_shell[0]) ? pw->pw_shell : cmd;

	if (args) {
		prog = args[0];
		arg = NULL;
	} else if (persist_is_ephemeral() && persist_get_altcmd()[0]) {
		prog = sh;
		eph_args[0] = sh;
		eph_args[1] = "-ic";
		eph_args[2] = (char *)persist_get_altcmd();
		eph_args[3] = NULL;
		args = eph_args;
	} else if (scroll) {
		prog = scroll;
		arg = utmp ? utmp : sh;
	} else if (utmp) {
		prog = utmp;
		arg = NULL;
	} else {
		prog = sh;
		arg = NULL;
	}
	DEFAULT(args, ((char *[]) {prog, arg, NULL}));

	unsetenv("COLUMNS");
	unsetenv("LINES");
	unsetenv("TERMCAP");
	setenv("LOGNAME", pw->pw_name, 1);
	setenv("USER", pw->pw_name, 1);
	setenv("SHELL", sh, 1);
	setenv("HOME", pw->pw_dir, 1);
	setenv("TERM", termname, 1);

	signal(SIGCHLD, SIG_DFL);
	signal(SIGHUP, SIG_DFL);
	signal(SIGINT, SIG_DFL);
	signal(SIGQUIT, SIG_DFL);
	signal(SIGTERM, SIG_DFL);
	signal(SIGALRM, SIG_DFL);
	/* The macOS reveal handshake ignores SIGUSR1 in st itself; exec keeps
	 * ignored signals, so the shell and its jobs would inherit that. */
	signal(SIGUSR1, SIG_DFL);

	if (persist_get_cwd()[0])
		chdir(persist_get_cwd());

	execvp(prog, args);
	_exit(1);
}

void
sigchld(int a)
{
	(void)a;
	childexited = 1;
}

int
childready(void)
{
	return childexited;
}

pid_t
ttypid(void)
{
	return pid;
}

void
reapchild(void)
{
	int stat;
	pid_t p;

	if ((p = waitpid(pid, &stat, WNOHANG)) < 0)
		die("waiting for pid %hd failed: %s\n", pid, strerror(errno));

	if (pid != p)
		return;

	/* Shell exited — save and cleanup persist dir */
	xcleanup();
	persist_save();
	persist_cleanup();

	if (WIFEXITED(stat) && WEXITSTATUS(stat))
		die("child exited with status %d\n", WEXITSTATUS(stat));
	else if (WIFSIGNALED(stat))
		die("child terminated due to signal %d\n", WTERMSIG(stat));
	_exit(0);
}

void
stty(char **args)
{
	char cmd[_POSIX_ARG_MAX], **p, *q, *s;
	size_t n, siz;

	if ((n = strlen(stty_args)) > sizeof(cmd)-1)
		die("incorrect stty parameters\n");
	memcpy(cmd, stty_args, n);
	q = cmd + n;
	siz = sizeof(cmd) - n;
	for (p = args; p && (s = *p); ++p) {
		if ((n = strlen(s)) > siz-1)
			die("stty parameter length too long\n");
		*q++ = ' ';
		memcpy(q, s, n);
		q += n;
		siz -= n + 1;
	}
	*q = '\0';
	if (system(cmd) != 0)
		perror("Couldn't call stty");
}

int
ttynew(const char *line, char *cmd, const char *out, char **args)
{
	int m, s;

	if (out) {
		term.mode |= MODE_PRINT;
		iofd = (!strcmp(out, "-")) ?
			  1 : open(out, O_WRONLY | O_CREAT, 0666);
		if (iofd < 0) {
			fprintf(stderr, "Error opening %s:%s\n",
				out, strerror(errno));
		}
	}

	if (line) {
		if ((cmdfd = open(line, O_RDWR)) < 0)
			die("open line '%s' failed: %s\n",
			    line, strerror(errno));
		dup2(cmdfd, 0);
		stty(args);
#ifndef ST_NATIVE_MACOS
		fcntl(cmdfd, F_SETFL, fcntl(cmdfd, F_GETFL) | O_NONBLOCK);
#endif
		return cmdfd;
	}

	/* seems to work fine on linux, openbsd and freebsd */
	if (openpty(&m, &s, NULL, NULL, NULL) < 0)
		die("openpty failed: %s\n", strerror(errno));

	switch (pid = fork()) {
	case -1:
		die("fork failed: %s\n", strerror(errno));
		break;
	case 0:
		close(iofd);
		close(m);
		setsid(); /* create a new process group */
		dup2(s, 0);
		dup2(s, 1);
		dup2(s, 2);
		if (ioctl(s, TIOCSCTTY, NULL) < 0)
			die("ioctl TIOCSCTTY failed: %s\n", strerror(errno));
		if (s > 2)
			close(s);
#ifdef __OpenBSD__
		if (pledge("stdio getpw proc exec", NULL) == -1)
			die("pledge\n");
#endif
		execsh(cmd, args);
		break;
	default:
#ifdef __OpenBSD__
		if (pledge("stdio rpath tty proc", NULL) == -1)
			die("pledge\n");
#endif
		close(s);
		cmdfd = m;
#ifndef ST_NATIVE_MACOS
		/* ttywriteraw() queues instead of blocking (macos/pty.m sets its
		 * own); ttyread() treats EAGAIN as nothing to read. */
		fcntl(m, F_SETFL, fcntl(m, F_GETFL) | O_NONBLOCK);
#endif
		signal(SIGCHLD, sigchld);
		break;
	}
	return cmdfd;
}

/* Child output not parsed yet: an incomplete UTF-8 sequence at the end of
 * what was read waits here for the rest. */
static char ttybuf[262144];
static int ttybuflen;

static void
ttyparsebuf(void)
{
	int written = twrite(ttybuf, ttybuflen, 0);

	ttybuflen -= written;
	/* keep any incomplete UTF-8 byte sequence for the next call */
	if (ttybuflen > 0)
		memmove(ttybuf, ttybuf + written, ttybuflen);
}

/* Parse child output that a backend read itself (macOS reads the PTY on
 * its own queue). */
void
ttyparse(const char *data, size_t n)
{
	while (n > 0) {
		size_t chunk = MIN(n, LEN(ttybuf) - (size_t)ttybuflen);
		memcpy(ttybuf + ttybuflen, data, chunk);
		ttybuflen += chunk;
		data += chunk;
		n -= chunk;
		ttyparsebuf();
	}
}

/* A backend reading the PTY itself saw end of file (error 0) or a read
 * error: what ttyread() does then. */
void
ttyclosed(int error)
{
	if (!error) {
		reapchild();	/* exits once the child is gone */
		return;
	}
	if (error == EIO) {
		xcleanup();
		persist_save();
		persist_cleanup();
		exit(0);
	}
	die("couldn't read from shell: %s\n", strerror(error));
}

size_t
ttyread(void)
{
	char *buf = ttybuf;
	int ret;

	/* append read bytes to unprocessed bytes */
	ret = read(cmdfd, buf+ttybuflen, LEN(ttybuf)-ttybuflen);

	switch (ret) {
	case 0:
		reapchild();
	case -1:
		if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK)
			return 0;
		if (errno == EIO) {
			/* Linux ptys report EIO when the slave side closes.  This can
			 * arrive before SIGCHLD is observed; treat it as normal child exit
			 * instead of turning short-lived -e commands into terminal errors. */
			xcleanup();
			persist_save();
			persist_cleanup();
			exit(0);
		}
		die("couldn't read from shell: %s\n", strerror(errno));
	default:
		ttybuflen += ret;
		ttyparsebuf();
		return ret;
	}
}

void
ttywrite(const char *s, size_t n, int may_echo)
{
	const char *next;
	Arg arg = (Arg) { .i = term.scr };

	kscrolldown(&arg);

	if (may_echo && IS_SET(MODE_ECHO))
		twrite(s, n, 1);

	if (!ttyroom(IS_SET(MODE_CRLF) && n <= SIZE_MAX / 2 ? 2 * n : n))
		return;
	if (!IS_SET(MODE_CRLF)) {
		ttywriteraw(s, n);
		return;
	}

	/* This is similar to how the kernel handles ONLCR for ttys */
	while (n > 0) {
		if (*s == '\r') {
			next = s + 1;
			ttywriteraw("\r\n", 2);
		} else {
			next = memchr(s, '\r', n);
			DEFAULT(next, s + n);
			ttywriteraw(s, next - s);
		}
		n -= next - s;
		s = next;
	}
}

#ifndef ST_NATIVE_MACOS
/* Bytes for the child that the PTY could not take yet, in order: run()
 * flushes them when the PTY is writable. */
#define TTYQUEUE_MAX (16U * 1024U * 1024U)
static char *ttyqueue;
static size_t ttyqueuehead, ttyqueuelen, ttyqueuecap;
static int ttydropping;	/* warned about the current stall */
#endif

/* Write queued bytes without blocking; returns 1 while some remain. */
int
ttyflush(void)
{
#ifdef ST_NATIVE_MACOS
	return 0;	/* macos/pty.m queues and flushes on its own */
#else
	while (ttyqueuehead < ttyqueuelen) {
		ssize_t r = write(cmdfd, ttyqueue + ttyqueuehead,
		    ttyqueuelen - ttyqueuehead);
		if (r < 0) {
			if (errno == EINTR)
				continue;
			if (errno == EAGAIN || errno == EWOULDBLOCK)
				return 1;
			die("write error on tty: %s\n", strerror(errno));
		}
		ttyqueuehead += (size_t)r;
	}
	ttyqueuehead = ttyqueuelen = 0;
	ttydropping = 0;
	return 0;
#endif
}

/* Whether one ttywrite() of up to n bytes fits in the queue: a write is
 * taken or dropped whole, never in pieces (CRLF translation splits it). */
static int
ttyroom(size_t n)
{
#ifdef ST_NATIVE_MACOS
	(void)n;
	return 1;	/* macos/pty.m bounds its own queue */
#else
	size_t queued = ttyqueuelen - ttyqueuehead;

	if (n <= TTYQUEUE_MAX && queued <= TTYQUEUE_MAX - n)
		return 1;
	if (!ttydropping)
		fprintf(stderr, "st: dropping input: the program hasn't read "
		    "%zu bytes written to it\n", queued);
	ttydropping = 1;
	return 0;
#endif
}

static void
ttywriteraw(const char *s, size_t n)
{
#ifdef ST_NATIVE_MACOS
	macos_pty_write(s, n);
#else
	/*
	 * Never block or read here.  Upstream st waited for a full PTY by
	 * draining the child's output with a nested ttyread(), but a reply
	 * written while parsing output (ttyread -> twrite -> ... -> ttywrite)
	 * then re-entered ttyread() and corrupted the buffer being parsed.
	 * The descriptor is nonblocking; what it can't take now waits in the
	 * queue, so st keeps reading even while the child isn't.
	 */
	if (ttyqueuehead && ttyqueuelen + n > ttyqueuecap) {
		memmove(ttyqueue, ttyqueue + ttyqueuehead,
		    ttyqueuelen - ttyqueuehead);
		ttyqueuelen -= ttyqueuehead;
		ttyqueuehead = 0;
	}
	if (ttyqueuelen + n > ttyqueuecap) {
		size_t cap = ttyqueuecap ? ttyqueuecap : 4096;
		while (cap < ttyqueuelen + n)
			cap *= 2;
		ttyqueue = xrealloc(ttyqueue, cap);
		ttyqueuecap = cap;
	}
	memcpy(ttyqueue + ttyqueuelen, s, n);
	ttyqueuelen += n;
	ttyflush();
#endif
}

void
ttyresize(int tw, int th)
{
	struct winsize w;

	w.ws_row = term.row;
	w.ws_col = term.col;
	w.ws_xpixel = tw;
	w.ws_ypixel = th;
	if (ioctl(cmdfd, TIOCSWINSZ, &w) < 0)
		fprintf(stderr, "Couldn't set window size: %s\n", strerror(errno));
}

/* Build a Line -> viewport-row hash once per frame.  Placements are anchored
 * to stable Line allocations, and resolving every placement by rescanning the
 * 32K history ring would otherwise make image drawing quadratic. */
static size_t
lineviewslot(Line line)
{
	uintptr_t value = (uintptr_t)line >> 4;
	return (size_t)((value ^ (value >> 17)) * UINT64_C(11400714819323198485)) &
	    (lineviewcap - 1);
}

static void
lineviewinsert(Line line, int row)
{
	size_t slot;
	if (!line)
		return;
	for (slot = lineviewslot(line); lineview[slot].line &&
	    lineview[slot].line != line; slot = (slot + 1) & (lineviewcap - 1))
		;
	lineview[slot] = (LineViewEntry){line, row};
}

void
tlineviewprepare(void)
{
	int i, idx, oldest, top, count = term.row;
	size_t wanted = 16;

	lineviewalt = !!IS_SET(MODE_ALTSCREEN);
	if (!lineviewalt)
		count += term.histn;
	while (wanted < (size_t)MAX(1, count) * 2)
		wanted *= 2;
	if (wanted > lineviewcap) {
		lineview = xrealloc(lineview, wanted * sizeof(*lineview));
		lineviewcap = wanted;
	}
	memset(lineview, 0, lineviewcap * sizeof(*lineview));
	if (lineviewalt) {
		for (i = 0; i < term.row; i++)
			lineviewinsert(term.line[i], i);
		return;
	}

	top = term.histn - term.scr;
	oldest = (term.histi - term.histn + 1 + HISTSIZE) % HISTSIZE;
	for (i = 0; i < term.histn; i++) {
		idx = (oldest + i) % HISTSIZE;
		lineviewinsert(term.hist[idx], i - top);
	}
	for (i = 0; i < term.row; i++)
		lineviewinsert(term.line[i], term.histn + i - top);
}

Line
tlineviewline(int row)
{
	if (row < 0 || row >= term.row)
		return NULL;
	return TLINE(row);
}

/* Any line in the scrolled view coordinates, including rows just outside the
 * viewport that smooth scrolling exposes; NULL past either end of the buffer. */
Line
tviewline(int y)
{
	if (IS_SET(MODE_ALTSCREEN))
		return BETWEEN(y, 0, term.row - 1) ? term.line[y] : NULL;
	if (y < term.scr - term.histn || y >= term.scr + term.row)
		return NULL;
	return TLINE(y);
}

int
tscrolled(void)
{
	return term.scr;
}

int
thistlen(void)
{
	return term.histn;
}

int
tlineviewrow(Line target, int alt)
{
	size_t slot;

	if (!target || !lineviewcap || alt != lineviewalt ||
	    alt != !!IS_SET(MODE_ALTSCREEN))
		return INT_MIN;
	for (slot = lineviewslot(target); lineview[slot].line;
	    slot = (slot + 1) & (lineviewcap - 1))
		if (lineview[slot].line == target)
			return lineview[slot].row;
	/* A line an app-driven glide pushed out, still drawn past the edge. */
	return smoothscroll_copy_row(target);
}

static int
tlineviewrowslow(Line target, int alt)
{
	int i, idx, oldest, top;

	if (!target || alt != !!IS_SET(MODE_ALTSCREEN))
		return INT_MIN;
	if (alt) {
		for (i = 0; i < term.row; i++)
			if (term.line[i] == target)
				return i;
		return INT_MIN;
	}
	top = term.histn - term.scr;
	oldest = (term.histi - term.histn + 1 + HISTSIZE) % HISTSIZE;
	for (i = 0; i < term.histn; i++) {
		idx = (oldest + i) % HISTSIZE;
		if (term.hist[idx] == target)
			return i - top;
	}
	for (i = 0; i < term.row; i++)
		if (term.line[i] == target)
			return term.histn + i - top;
	return INT_MIN;
}

void
ttyhangup(void)
{
	/* Send SIGHUP to shell */
	kill(pid, SIGHUP);
}

int
tattrset(int attr)
{
	int i, j;

	for (i = 0; i < term.row-1; i++) {
		for (j = 0; j < term.col-1; j++) {
			if (term.line[i][j].mode & attr)
				return 1;
		}
	}

	return 0;
}

int
tisaltscreen(void)
{
	return IS_SET(MODE_ALTSCREEN);
}

void
tsetdirt(int top, int bot)
{
	int i;

	LIMIT(top, 0, term.row-1);
	LIMIT(bot, 0, term.row-1);

	for (i = top; i <= bot; i++)
		term.dirty[i] = 1;
}

void
tsetdirtattr(int attr)
{
	int i, j;

	for (i = 0; i < term.row-1; i++) {
		for (j = 0; j < term.col-1; j++) {
			if (term.line[i][j].mode & attr) {
				tsetdirt(i, i);
				break;
			}
		}
	}
}

void
tfulldirt(void)
{
	tsetdirt(0, term.row-1);
}

void
tcursor(int mode)
{
	static TCursor c[2];
	int alt = IS_SET(MODE_ALTSCREEN);

	if (mode == CURSOR_SAVE) {
		c[alt] = term.c;
	} else if (mode == CURSOR_LOAD) {
		term.c = c[alt];
		tmoveto(c[alt].x, c[alt].y);
	}
}

void
treset(void)
{
	uint i;
	graphics_reset();
	smoothscroll_decsclm(0);
	smoothscroll_app_mode(0);

	term.c = (TCursor){{
		.mode = ATTR_NULL,
		.fg = defaultfg,
		.bg = defaultbg
	}, .x = 0, .y = 0, .state = CURSOR_DEFAULT};

	memset(term.tabs, 0, term.col * sizeof(*term.tabs));
	for (i = tabspaces; i < term.col; i += tabspaces)
		term.tabs[i] = 1;
	term.top = 0;
	term.bot = term.row - 1;
	term.mode = MODE_WRAP|MODE_UTF8;
	memset(term.trantbl, CS_USA, sizeof(term.trantbl));
	term.charset = 0;

	for (i = 0; i < 2; i++) {
		tmoveto(0, 0);
		tcursor(CURSOR_SAVE);
		tclearregion(0, 0, term.col-1, term.row-1);
		tswapscreen();
	}
}

void
tnew(int col, int row)
{
	term = (Term){ .c = { .attr = { .fg = defaultfg, .bg = defaultbg } } };
	tresize(col, row);
	treset();
}

void
tswapscreen(void)
{
	Line *tmp = term.line;

	term.line = term.alt;
	term.alt = tmp;
	term.mode ^= MODE_ALTSCREEN;
	tfulldirt();
}

void
kscrolldown(const Arg* a)
{
	int n = a->i;

	if (n < 0)
		n = term.row + n;

	if (n > term.scr)
		n = term.scr;

	if (term.scr > 0) {
		term.scr -= n;
		selscroll(0, -n);
		tfulldirt();
	}
}

void
kscrollup(const Arg* a)
{
	int n = a->i;

	if (n < 0)
		n = term.row + n;
	if (n > term.histn - term.scr)
		n = term.histn - term.scr;

	if (n > 0) {
		term.scr += n;
		selscroll(0, n);
		tfulldirt();
	}
}

void
tscrolldown(int orig, int n, int copyhist)
{
	int i, hadgraphics = graphics_placement_count() != 0;
	Line temp;

	LIMIT(n, 0, term.bot-orig+1);
	smoothscroll_region(term.top, term.bot, orig, -n);

	if (copyhist) {
		int oldest;

		term.histi = (term.histi - 1 + HISTSIZE) % HISTSIZE;
		graphics_recycle_line(term.hist[term.histi]);
		temp = term.hist[term.histi];
		if (!temp)
			temp = newlineblank(term.maxcol);
		term.hist[term.histi] = term.line[term.bot];
		term.line[term.bot] = temp;
		/* Reverse index shifts the valid ring backwards without changing
		 * histn.  Its new oldest row used to be supplied by the eagerly
		 * allocated blank ring, so materialize that one row lazily. */
		if (term.histn > 0) {
			oldest = (term.histi - term.histn + 1 + HISTSIZE) % HISTSIZE;
			if (!term.hist[oldest])
				term.hist[oldest] = newlineblank(term.maxcol);
		}
	} else
		for (i = term.bot-n+1; i <= term.bot; i++)
			graphics_recycle_line(term.line[i]);

	tsetdirt(orig, term.bot-n);
	tclearregion(0, term.bot-n+1, term.col-1, term.bot);

	for (i = term.bot; i >= orig+n; i--) {
		temp = term.line[i];
		term.line[i] = term.line[i-n];
		term.line[i-n] = temp;
	}

	if (term.scr == 0)
		selscroll(orig, n);
	if (hadgraphics)
		tfulldirt();
}

void
tscrollup(int orig, int n, int copyhist)
{
	int i, hadgraphics = graphics_placement_count() != 0;
	Line temp;

	LIMIT(n, 0, term.bot-orig+1);
	smoothscroll_region(term.top, term.bot, orig, n);

	if (copyhist) {
		term.histi = (term.histi + 1) % HISTSIZE;
		graphics_recycle_line(term.hist[term.histi]);
		temp = term.hist[term.histi];
		if (!temp)
			temp = newlineblank(term.maxcol);
		term.hist[term.histi] = term.line[orig];
		term.line[orig] = temp;
		if (term.histn < HISTSIZE)
			term.histn++;
	} else
		for (i = orig; i < orig+n; i++)
			graphics_recycle_line(term.line[i]);

	/* Never above the oldest line: without copyhist the history has not
	 * grown, and there is no line there to draw. */
	if (term.scr > 0 && term.scr < HISTSIZE)
		term.scr = MIN(term.scr + n, MIN(term.histn, HISTSIZE-1));

	tclearregion(0, orig, term.col-1, orig+n-1);
	tsetdirt(orig+n, term.bot);

	for (i = orig; i <= term.bot-n; i++) {
		temp = term.line[i];
		term.line[i] = term.line[i+n];
		term.line[i+n] = temp;
	}

	if (term.scr == 0)
		selscroll(orig, -n);
	if (hadgraphics)
		tfulldirt();
}

void
selscroll(int orig, int n)
{
	if (sel.ob.x == -1 || sel.alt != IS_SET(MODE_ALTSCREEN))
		return;

	if (BETWEEN(sel.nb.y, orig, term.bot) != BETWEEN(sel.ne.y, orig, term.bot)) {
		selclear();
	} else if (BETWEEN(sel.nb.y, orig, term.bot)) {
		sel.ob.y += n;
		sel.oe.y += n;
		if (sel.ob.y < term.top || sel.ob.y > term.bot ||
		    sel.oe.y < term.top || sel.oe.y > term.bot) {
			selclear();
		} else {
			selnormalize();
		}
	}
}

void
tnewline(int first_col)
{
	int y = term.c.y;

	if (y == term.bot) {
		tscrollup(term.top, 1, 1);
	} else {
		y++;
	}
	tmoveto(first_col ? 0 : term.c.x, y);
}

/* Kitty placements advance like a cell rectangle: preserve the starting
 * column while visiting its remaining rows, then leave the cursor immediately
 * to the right of the last row (wrapping once when necessary). */
static void
tgraphicscursor(int columns, int rows)
{
	int row;

	for (row = 1; row < rows; row++)
		tnewline(0);
	if (term.c.x + columns >= term.col)
		tnewline(1);
	else
		tmoveto(term.c.x + columns, term.c.y);
}

void
csiparse(void)
{
	char *p = csiescseq.buf, *np;
	long int v;
	int sep = ';'; /* colon or semi-colon, but not both */

	csiescseq.narg = 0;
	if (*p == '?') {
		csiescseq.priv = 1;
		p++;
	}

	csiescseq.buf[csiescseq.len] = '\0';
	while (p < csiescseq.buf+csiescseq.len) {
		np = NULL;
		v = strtol(p, &np, 10);
		if (np == p)
			v = 0;
		if (v == LONG_MAX || v == LONG_MIN)
			v = -1;
		csiescseq.arg[csiescseq.narg++] = v;
		p = np;
		if (sep == ';' && *p == ':')
			sep = ':'; /* allow override to colon once */
		if (*p != sep || csiescseq.narg == ESC_ARG_SIZ)
			break;
		p++;
	}
	csiescseq.mode[0] = *p++;
	csiescseq.mode[1] = (p < csiescseq.buf+csiescseq.len) ? *p : '\0';
}

/* for absolute user moves, when decom is set */
void
tmoveato(int x, int y)
{
	tmoveto(x, y + ((term.c.state & CURSOR_ORIGIN) ? term.top: 0));
}

void
tmoveto(int x, int y)
{
	int miny, maxy;

	if (term.c.state & CURSOR_ORIGIN) {
		miny = term.top;
		maxy = term.bot;
	} else {
		miny = 0;
		maxy = term.row - 1;
	}
	term.c.state &= ~CURSOR_WRAPNEXT;
	term.c.x = LIMIT(x, 0, term.col-1);
	term.c.y = LIMIT(y, miny, maxy);
}

void
tsetchar(Rune u, const Glyph *attr, int x, int y)
{
	static const char *vt100_0[62] = { /* 0x41 - 0x7e */
		"↑", "↓", "→", "←", "█", "▚", "☃", /* A - G */
		0, 0, 0, 0, 0, 0, 0, 0, /* H - O */
		0, 0, 0, 0, 0, 0, 0, 0, /* P - W */
		0, 0, 0, 0, 0, 0, 0, " ", /* X - _ */
		"◆", "▒", "␉", "␌", "␍", "␊", "°", "±", /* ` - g */
		"␤", "␋", "┘", "┐", "┌", "└", "┼", "⎺", /* h - o */
		"⎻", "─", "⎼", "⎽", "├", "┤", "┴", "┬", /* p - w */
		"│", "≤", "≥", "π", "≠", "£", "·", /* x - ~ */
	};

	/*
	 * The table is proudly stolen from rxvt.
	 */
	if (term.trantbl[term.charset] == CS_GRAPHIC0 &&
	   BETWEEN(u, 0x41, 0x7e) && vt100_0[u - 0x41])
		utf8decode(vt100_0[u - 0x41], &u, UTF_SIZ);

	if (term.line[y][x].mode & ATTR_WIDE) {
		if (x+1 < term.col) {
			term.line[y][x+1].u = ' ';
			term.line[y][x+1].mode &= ~ATTR_WDUMMY;
		}
	} else if (x > 0 && term.line[y][x].mode & ATTR_WDUMMY) {
		term.line[y][x-1].u = ' ';
		term.line[y][x-1].mode &= ~ATTR_WIDE;
	}

	term.dirty[y] = 1;
	term.line[y][x] = *attr;
	term.line[y][x].u = u;
}

void
tclearregion(int x1, int y1, int x2, int y2)
{
	int x, y, temp;
	Glyph *gp;

	if (x1 > x2)
		temp = x1, x1 = x2, x2 = temp;
	if (y1 > y2)
		temp = y1, y1 = y2, y2 = temp;

	LIMIT(x1, 0, term.maxcol-1);
	LIMIT(x2, 0, term.maxcol-1);
	LIMIT(y1, 0, term.row-1);
	LIMIT(y2, 0, term.row-1);

	for (y = y1; y <= y2; y++) {
		term.dirty[y] = 1;
		for (x = x1; x <= x2; x++) {
			gp = &term.line[y][x];
			if (selected(x, y))
				selclear();
			gp->fg = term.c.attr.fg;
			gp->bg = term.c.attr.bg;
			gp->mode = 0;
			gp->u = ' ';
		}
	}
}

void
tdeletechar(int n)
{
	int dst, src, size;
	Glyph *line;

	LIMIT(n, 0, term.col - term.c.x);

	dst = term.c.x;
	src = term.c.x + n;
	size = term.col - src;
	line = term.line[term.c.y];

	memmove(&line[dst], &line[src], size * sizeof(Glyph));
	tclearregion(term.col-n, term.c.y, term.col-1, term.c.y);
}

void
tinsertblank(int n)
{
	int dst, src, size;
	Glyph *line;

	LIMIT(n, 0, term.col - term.c.x);

	dst = term.c.x + n;
	src = term.c.x;
	size = term.col - dst;
	line = term.line[term.c.y];

	memmove(&line[dst], &line[src], size * sizeof(Glyph));
	tclearregion(src, term.c.y, dst - 1, term.c.y);
}

void
tinsertblankline(int n)
{
	if (BETWEEN(term.c.y, term.top, term.bot))
		tscrolldown(term.c.y, n, 0);
}

void
tdeleteline(int n)
{
	if (BETWEEN(term.c.y, term.top, term.bot))
		tscrollup(term.c.y, n, 0);
}

int32_t
tdefcolor(const int *attr, int *npar, int l)
{
	int32_t idx = -1;
	uint r, g, b;

	switch (attr[*npar + 1]) {
	case 2: /* direct color in RGB space */
		if (*npar + 4 >= l) {
			fprintf(stderr,
				"erresc(38): Incorrect number of parameters (%d)\n",
				*npar);
			break;
		}
		r = attr[*npar + 2];
		g = attr[*npar + 3];
		b = attr[*npar + 4];
		*npar += 4;
		if (!BETWEEN(r, 0, 255) || !BETWEEN(g, 0, 255) || !BETWEEN(b, 0, 255))
			fprintf(stderr, "erresc: bad rgb color (%u,%u,%u)\n",
				r, g, b);
		else
			idx = TRUECOLOR(r, g, b);
		break;
	case 5: /* indexed color */
		if (*npar + 2 >= l) {
			fprintf(stderr,
				"erresc(38): Incorrect number of parameters (%d)\n",
				*npar);
			break;
		}
		*npar += 2;
		if (!BETWEEN(attr[*npar], 0, 255))
			fprintf(stderr, "erresc: bad fgcolor %d\n", attr[*npar]);
		else
			idx = attr[*npar];
		break;
	case 0: /* implemented defined (only foreground) */
	case 1: /* transparent */
	case 3: /* direct color in CMY space */
	case 4: /* direct color in CMYK space */
	default:
		fprintf(stderr,
		        "erresc(38): gfx attr %d unknown\n", attr[*npar]);
		break;
	}

	return idx;
}

void
tsetattr(const int *attr, int l)
{
	int i;
	int32_t idx;

	for (i = 0; i < l; i++) {
		switch (attr[i]) {
		case 0:
			term.c.attr.mode &= ~(
				ATTR_BOLD       |
				ATTR_FAINT      |
				ATTR_ITALIC     |
				ATTR_UNDERLINE  |
				ATTR_BLINK      |
				ATTR_REVERSE    |
				ATTR_INVISIBLE  |
				ATTR_STRUCK     );
			term.c.attr.fg = defaultfg;
			term.c.attr.bg = defaultbg;
			break;
		case 1:
			term.c.attr.mode |= ATTR_BOLD;
			break;
		case 2:
			term.c.attr.mode |= ATTR_FAINT;
			break;
		case 3:
			term.c.attr.mode |= ATTR_ITALIC;
			break;
		case 4:
			term.c.attr.mode |= ATTR_UNDERLINE;
			break;
		case 5: /* slow blink */
			/* FALLTHROUGH */
		case 6: /* rapid blink */
			term.c.attr.mode |= ATTR_BLINK;
			break;
		case 7:
			term.c.attr.mode |= ATTR_REVERSE;
			break;
		case 8:
			term.c.attr.mode |= ATTR_INVISIBLE;
			break;
		case 9:
			term.c.attr.mode |= ATTR_STRUCK;
			break;
		case 22:
			term.c.attr.mode &= ~(ATTR_BOLD | ATTR_FAINT);
			break;
		case 23:
			term.c.attr.mode &= ~ATTR_ITALIC;
			break;
		case 24:
			term.c.attr.mode &= ~ATTR_UNDERLINE;
			break;
		case 25:
			term.c.attr.mode &= ~ATTR_BLINK;
			break;
		case 27:
			term.c.attr.mode &= ~ATTR_REVERSE;
			break;
		case 28:
			term.c.attr.mode &= ~ATTR_INVISIBLE;
			break;
		case 29:
			term.c.attr.mode &= ~ATTR_STRUCK;
			break;
		case 38:
			if ((idx = tdefcolor(attr, &i, l)) >= 0)
				term.c.attr.fg = idx;
			break;
		case 39: /* set foreground color to default */
			term.c.attr.fg = defaultfg;
			break;
		case 48:
			if ((idx = tdefcolor(attr, &i, l)) >= 0)
				term.c.attr.bg = idx;
			break;
		case 49: /* set background color to default */
			term.c.attr.bg = defaultbg;
			break;
		case 58:
			/* This starts a sequence to change the color of
			 * "underline" pixels. We don't support that and
			 * instead eat up a following "5;n" or "2;r;g;b". */
			tdefcolor(attr, &i, l);
			break;
		default:
			if (BETWEEN(attr[i], 30, 37)) {
				term.c.attr.fg = attr[i] - 30;
			} else if (BETWEEN(attr[i], 40, 47)) {
				term.c.attr.bg = attr[i] - 40;
			} else if (BETWEEN(attr[i], 90, 97)) {
				term.c.attr.fg = attr[i] - 90 + 8;
			} else if (BETWEEN(attr[i], 100, 107)) {
				term.c.attr.bg = attr[i] - 100 + 8;
			} else {
				fprintf(stderr,
					"erresc(default): gfx attr %d unknown\n",
					attr[i]);
				csidump();
			}
			break;
		}
	}
}

void
tsetscroll(int t, int b)
{
	int temp;

	LIMIT(t, 0, term.row-1);
	LIMIT(b, 0, term.row-1);
	if (t > b) {
		temp = t;
		t = b;
		b = temp;
	}
	term.top = t;
	term.bot = b;
}

void
tsetmode(int priv, int set, const int *args, int narg)
{
	int alt; const int *lim;

	for (lim = args + narg; args < lim; ++args) {
		if (priv) {
			switch (*args) {
			case 1: /* DECCKM -- Cursor key */
				xsetmode(set, MODE_APPCURSOR);
				break;
			case 5: /* DECSCNM -- Reverse video */
				xsetmode(set, MODE_REVERSE);
				break;
			case 6: /* DECOM -- Origin */
				MODBIT(term.c.state, set, CURSOR_ORIGIN);
				tmoveato(0, 0);
				break;
			case 7: /* DECAWM -- Auto wrap */
				MODBIT(term.mode, set, MODE_WRAP);
				break;
			case 4:  /* DECSCLM -- Smooth scroll (region opt-in) */
				smoothscroll_decsclm(set);
				break;
			case 2032: /* app-driven smooth scrolling */
				smoothscroll_app_mode(set);
				tfulldirt();
				break;
			case 0:  /* Error (IGNORED) */
			case 2:  /* DECANM -- ANSI/VT52 (IGNORED) */
			case 3:  /* DECCOLM -- Column  (IGNORED) */
			case 8:  /* DECARM -- Auto repeat (IGNORED) */
			case 18: /* DECPFF -- Printer feed (IGNORED) */
			case 19: /* DECPEX -- Printer extent (IGNORED) */
			case 42: /* DECNRCM -- National characters (IGNORED) */
			case 12: /* att610 -- Start blinking cursor (IGNORED) */
				break;
			case 25: /* DECTCEM -- Text Cursor Enable Mode */
				xsetmode(!set, MODE_HIDE);
				break;
			case 9:    /* X10 mouse compatibility mode */
				xsetpointermotion(0);
				xsetmode(0, MODE_MOUSE);
				xsetmode(set, MODE_MOUSEX10);
				break;
			case 1000: /* 1000: report button press */
				xsetpointermotion(0);
				xsetmode(0, MODE_MOUSE);
				xsetmode(set, MODE_MOUSEBTN);
				break;
			case 1002: /* 1002: report motion on button press */
				xsetpointermotion(0);
				xsetmode(0, MODE_MOUSE);
				xsetmode(set, MODE_MOUSEMOTION);
				break;
			case 1003: /* 1003: enable all mouse motions */
				xsetpointermotion(set);
				xsetmode(0, MODE_MOUSE);
				xsetmode(set, MODE_MOUSEMANY);
				break;
			case 1004: /* 1004: send focus events to tty */
				break;
			case 1006: /* 1006: extended reporting mode */
				xsetmode(set, MODE_MOUSESGR);
				break;
			case 1034: /* 1034: enable 8-bit mode for keyboard input */
				xsetmode(set, MODE_8BIT);
				break;
			case 1049: /* swap screen & set/restore cursor as xterm */
				if (!allowaltscreen)
					break;
				tcursor((set) ? CURSOR_SAVE : CURSOR_LOAD);
				/* FALLTHROUGH */
			case 47: /* swap screen buffer */
			case 1047: /* swap screen buffer */
				if (!allowaltscreen)
					break;
				alt = IS_SET(MODE_ALTSCREEN);
				/* DECSET 1049 enters a freshly cleared alternate image
				 * buffer.  Existing st behavior also clears that buffer on
				 * exit, so mirror both text lifecycle points. */
				if (alt || (set && *args == 1049))
					graphics_clear_buffer(1);
				if (alt) {
					tclearregion(0, 0, term.col-1,
							term.row-1);
				}
				if (set ^ alt) /* set is always 1 or 0 */
					tswapscreen();
				if (*args != 1049)
					break;
				/* FALLTHROUGH */
			case 1048: /* save/restore cursor (like DECSC/DECRC) */
				tcursor((set) ? CURSOR_SAVE : CURSOR_LOAD);
				break;
			case 2004: /* 2004: bracketed paste mode */
				xsetmode(set, MODE_BRCKTPASTE);
				break;
			case 2026: /* synchronized output */
				xsetmode(set, MODE_SYNC);
				break;
			case 5522: /* DEC private paste-event mode */
				xsetmode(set, MODE_PASTEEVENT);
				break;
			case 7778: /* modifier change reports (docs/modifier-report.md) */
				xsetmode(set, MODE_MODREPORT);
				break;
			/* Not implemented mouse modes. See comments there. */
			case 1001: /* mouse highlight mode; can hang the
				      terminal by design when implemented. */
			case 1005: /* UTF-8 mouse mode; will confuse
				      applications not supporting UTF-8
				      and luit. */
			case 1015: /* urxvt mangled mouse mode; incompatible
				      and can be mistaken for other control
				      codes. */
				break;
			default:
				fprintf(stderr,
					"erresc: unknown private set/reset mode %d\n",
					*args);
				break;
			}
		} else {
			switch (*args) {
			case 0:  /* Error (IGNORED) */
				break;
			case 2:
				xsetmode(set, MODE_KBDLOCK);
				break;
			case 4:  /* IRM -- Insertion-replacement */
				MODBIT(term.mode, set, MODE_INSERT);
				break;
			case 12: /* SRM -- Send/Receive */
				MODBIT(term.mode, !set, MODE_ECHO);
				break;
			case 20: /* LNM -- Linefeed/new line */
				MODBIT(term.mode, set, MODE_CRLF);
				break;
			default:
				fprintf(stderr,
					"erresc: unknown set/reset mode %d\n",
					*args);
				break;
			}
		}
	}
}

void
csihandle(void)
{
	char buf[40];
	int len;

	/* Kitty keyboard protocol push/pop.  We only need enough of the
	 * progressive enhancement protocol to report key release events to apps
	 * that request them (CSI > flags u / CSI < u). */
	if (csiescseq.len >= 2 && csiescseq.buf[0] == '>'
	    && csiescseq.buf[csiescseq.len - 1] == 'u') {
		long flags = strtol(csiescseq.buf + 1, NULL, 10);
		xsetmode(flags & 2, MODE_KITTYKBD); /* report event types */
		return;
	}
	if (csiescseq.len >= 2 && csiescseq.buf[0] == '<'
	    && csiescseq.buf[csiescseq.len - 1] == 'u') {
		xsetmode(0, MODE_KITTYKBD);
		return;
	}
	/* DECRQM replies for supported DEC private modes. */
	if (csiescseq.priv && csiescseq.arg[0] == 2032 &&
		csiescseq.mode[0] == '$' && csiescseq.mode[1] == 'p') {
		int state = smoothscroll_app_state();
		len = snprintf(buf, sizeof(buf), "\033[?2032;%d$y",
			state < 0 ? 4 : state ? 1 : 2);
		ttywrite(buf, len, 0);
		return;
	}
	/* 2033: image clip regions for mode 2032 (OSC 2032 ; k).  Nothing to
	 * set: permanently set while app-driven smooth scrolling is available,
	 * permanently reset when it is configured off. */
	if (csiescseq.priv && csiescseq.arg[0] == 2033 &&
		csiescseq.mode[0] == '$' && csiescseq.mode[1] == 'p') {
		len = snprintf(buf, sizeof(buf), "\033[?2033;%d$y",
			smoothscroll_app_state() < 0 ? 4 : 3);
		ttywrite(buf, len, 0);
		return;
	}
	if (csiescseq.priv &&
		(csiescseq.arg[0] == 2026 || csiescseq.arg[0] == 5522 ||
		csiescseq.arg[0] == 7778) &&
		csiescseq.mode[0] == '$' && csiescseq.mode[1] == 'p') {
		unsigned int flag = csiescseq.arg[0] == 2026 ? MODE_SYNC :
		    csiescseq.arg[0] == 5522 ? MODE_PASTEEVENT : MODE_MODREPORT;
		len = snprintf(buf, sizeof(buf), "\033[?%d;%d$y",
			csiescseq.arg[0], xismode(flag) ? 1 : 2);
		ttywrite(buf, len, 0);
		return;
	}

	switch (csiescseq.mode[0]) {
	default:
	unknown:
		fprintf(stderr, "erresc: unknown csi ");
		csidump();
		/* die(""); */
		break;
	case '@': /* ICH -- Insert <n> blank char */
		DEFAULT(csiescseq.arg[0], 1);
		tinsertblank(csiescseq.arg[0]);
		break;
	case 'A': /* CUU -- Cursor <n> Up */
		DEFAULT(csiescseq.arg[0], 1);
		tmoveto(term.c.x, term.c.y-csiescseq.arg[0]);
		break;
	case 'B': /* CUD -- Cursor <n> Down */
	case 'e': /* VPR --Cursor <n> Down */
		DEFAULT(csiescseq.arg[0], 1);
		tmoveto(term.c.x, term.c.y+csiescseq.arg[0]);
		break;
	case 'i': /* MC -- Media Copy */
		switch (csiescseq.arg[0]) {
		case 0:
			tdump();
			break;
		case 1:
			tdumpline(term.c.y);
			break;
		case 2:
			tdumpsel();
			break;
		case 4:
			term.mode &= ~MODE_PRINT;
			break;
		case 5:
			term.mode |= MODE_PRINT;
			break;
		}
		break;
	case 'c': /* DA -- Device Attributes */
		if (csiescseq.arg[0] == 0)
			ttywrite(vtiden, strlen(vtiden), 0);
		break;
	case 'b': /* REP -- if last char is printable print it <n> more times */
		LIMIT(csiescseq.arg[0], 1, 65535);
		if (term.lastc)
			while (csiescseq.arg[0]-- > 0)
				tputc(term.lastc);
		break;
	case 'C': /* CUF -- Cursor <n> Forward */
	case 'a': /* HPR -- Cursor <n> Forward */
		DEFAULT(csiescseq.arg[0], 1);
		tmoveto(term.c.x+csiescseq.arg[0], term.c.y);
		break;
	case 'D': /* CUB -- Cursor <n> Backward */
		DEFAULT(csiescseq.arg[0], 1);
		tmoveto(term.c.x-csiescseq.arg[0], term.c.y);
		break;
	case 'E': /* CNL -- Cursor <n> Down and first col */
		DEFAULT(csiescseq.arg[0], 1);
		tmoveto(0, term.c.y+csiescseq.arg[0]);
		break;
	case 'F': /* CPL -- Cursor <n> Up and first col */
		DEFAULT(csiescseq.arg[0], 1);
		tmoveto(0, term.c.y-csiescseq.arg[0]);
		break;
	case 'g': /* TBC -- Tabulation clear */
		switch (csiescseq.arg[0]) {
		case 0: /* clear current tab stop */
			term.tabs[term.c.x] = 0;
			break;
		case 3: /* clear all the tabs */
			memset(term.tabs, 0, term.col * sizeof(*term.tabs));
			break;
		default:
			goto unknown;
		}
		break;
	case 'G': /* CHA -- Move to <col> */
	case '`': /* HPA */
		DEFAULT(csiescseq.arg[0], 1);
		tmoveto(csiescseq.arg[0]-1, term.c.y);
		break;
	case 'H': /* CUP -- Move to <row> <col> */
	case 'f': /* HVP */
		DEFAULT(csiescseq.arg[0], 1);
		DEFAULT(csiescseq.arg[1], 1);
		tmoveato(csiescseq.arg[1]-1, csiescseq.arg[0]-1);
		break;
	case 'I': /* CHT -- Cursor Forward Tabulation <n> tab stops */
		DEFAULT(csiescseq.arg[0], 1);
		tputtab(csiescseq.arg[0]);
		break;
		case 'J': /* ED -- Clear screen */
		switch (csiescseq.arg[0]) {
		case 0: /* below */
			tclearregion(term.c.x, term.c.y, term.col-1, term.c.y);
			if (term.c.y < term.row-1) {
				tclearregion(0, term.c.y+1, term.col-1,
						term.row-1);
			}
			break;
		case 1: /* above */
			if (term.c.y > 0)
				tclearregion(0, 0, term.col-1, term.c.y-1);
			tclearregion(0, term.c.y, term.c.x, term.c.y);
			break;
			case 2: /* all */
				graphics_clear_buffer(IS_SET(MODE_ALTSCREEN));
				if (!IS_SET(MODE_ALTSCREEN)) {
				int i, last_content = -1;
				/* Find last line with content */
				for (i = term.row - 1; i >= 0; i--) {
					if (tlinelen(i) > 0) {
						last_content = i;
						break;
					}
				}
				/* Scroll content lines into history, excluding the last
				 * content line (assumed to be prompt, will be redrawn) */
				for (i = 0; i < last_content; i++)
					tscrollup(0, 1, 1);
				/* Clear the screen */
				tclearregion(0, 0, term.col-1, term.row-1);
			} else {
				tclearregion(0, 0, term.col-1, term.row-1);
			}
			break;
		default:
			goto unknown;
		}
		break;
	case 'K': /* EL -- Clear line */
		switch (csiescseq.arg[0]) {
		case 0: /* right */
			tclearregion(term.c.x, term.c.y, term.col-1,
					term.c.y);
			break;
		case 1: /* left */
			tclearregion(0, term.c.y, term.c.x, term.c.y);
			break;
		case 2: /* all */
			tclearregion(0, term.c.y, term.col-1, term.c.y);
			break;
		}
		break;
	case 'S': /* SU -- Scroll <n> line up */
		if (csiescseq.priv) break;
		DEFAULT(csiescseq.arg[0], 1);
		tscrollup(term.top, csiescseq.arg[0], 0);
		break;
	case 'T': /* SD -- Scroll <n> line down */
		DEFAULT(csiescseq.arg[0], 1);
		tscrolldown(term.top, csiescseq.arg[0], 0);
		break;
	case 't': /* XTWINOPS -- report drawable and cell pixel geometry */
		if (!csiescseq.priv &&
		    (csiescseq.arg[0] == 14 || csiescseq.arg[0] == 16)) {
			int width, height, cellwidth, cellheight, n;
			char response[64];
			xgetdimensions(&width, &height, &cellwidth, &cellheight);
			if (csiescseq.arg[0] == 14)
				n = snprintf(response, sizeof(response), "\033[4;%d;%dt",
				    height, width);
			else
				n = snprintf(response, sizeof(response), "\033[6;%d;%dt",
				    cellheight, cellwidth);
			if (n > 0 && n < (int)sizeof(response))
				ttywrite(response, (size_t)n, 0);
		} else
			goto unknown;
		break;
	case 'L': /* IL -- Insert <n> blank lines */
		DEFAULT(csiescseq.arg[0], 1);
		tinsertblankline(csiescseq.arg[0]);
		break;
	case 'l': /* RM -- Reset Mode */
		tsetmode(csiescseq.priv, 0, csiescseq.arg, csiescseq.narg);
		break;
	case 'M': /* DL -- Delete <n> lines */
		DEFAULT(csiescseq.arg[0], 1);
		tdeleteline(csiescseq.arg[0]);
		break;
	case 'X': /* ECH -- Erase <n> char */
		DEFAULT(csiescseq.arg[0], 1);
		tclearregion(term.c.x, term.c.y,
				term.c.x + csiescseq.arg[0] - 1, term.c.y);
		break;
	case 'P': /* DCH -- Delete <n> char */
		DEFAULT(csiescseq.arg[0], 1);
		tdeletechar(csiescseq.arg[0]);
		break;
	case 'Z': /* CBT -- Cursor Backward Tabulation <n> tab stops */
		DEFAULT(csiescseq.arg[0], 1);
		tputtab(-csiescseq.arg[0]);
		break;
	case 'd': /* VPA -- Move to <row> */
		DEFAULT(csiescseq.arg[0], 1);
		tmoveato(term.c.x, csiescseq.arg[0]-1);
		break;
	case 'h': /* SM -- Set terminal mode */
		tsetmode(csiescseq.priv, 1, csiescseq.arg, csiescseq.narg);
		break;
	case 'm': /* SGR -- Terminal attribute (color) */
		tsetattr(csiescseq.arg, csiescseq.narg);
		break;
	case 'n': /* DSR -- Device Status Report */
		switch (csiescseq.arg[0]) {
		case 5: /* Status Report "OK" `0n` */
			ttywrite("\033[0n", sizeof("\033[0n") - 1, 0);
			break;
		case 6: /* Report Cursor Position (CPR) "<row>;<column>R" */
			len = snprintf(buf, sizeof(buf), "\033[%i;%iR",
			               term.c.y+1, term.c.x+1);
			ttywrite(buf, len, 0);
			break;
		default:
			goto unknown;
		}
		break;
	case 'r': /* DECSTBM -- Set Scrolling Region */
		if (csiescseq.priv) {
			goto unknown;
		} else {
			DEFAULT(csiescseq.arg[0], 1);
			DEFAULT(csiescseq.arg[1], term.row);
			tsetscroll(csiescseq.arg[0]-1, csiescseq.arg[1]-1);
			tmoveato(0, 0);
		}
		break;
	case 's': /* DECSC -- Save cursor position (ANSI.SYS) */
		tcursor(CURSOR_SAVE);
		break;
	case 'u': /* DECRC -- Restore cursor position (ANSI.SYS) */
		if (csiescseq.priv) {
			goto unknown;
		} else {
			tcursor(CURSOR_LOAD);
		}
		break;
	case ' ':
		switch (csiescseq.mode[1]) {
		case 'q': /* DECSCUSR -- Set Cursor Style */
			if (xsetcursor(csiescseq.arg[0]))
				goto unknown;
			break;
		default:
			goto unknown;
		}
		break;
	}
}

void
csidump(void)
{
	size_t i;
	uint c;

	fprintf(stderr, "ESC[");
	for (i = 0; i < csiescseq.len; i++) {
		c = csiescseq.buf[i] & 0xff;
		if (isprint(c)) {
			putc(c, stderr);
		} else if (c == '\n') {
			fprintf(stderr, "(\\n)");
		} else if (c == '\r') {
			fprintf(stderr, "(\\r)");
		} else if (c == 0x1b) {
			fprintf(stderr, "(\\e)");
		} else {
			fprintf(stderr, "(%02x)", c);
		}
	}
	putc('\n', stderr);
}

void
csireset(void)
{
	memset(&csiescseq, 0, sizeof(csiescseq));
}

void
osc_color_response(int num, int index, int is_osc4)
{
	int n;
	char buf[32];
	unsigned char r, g, b;

	if (xgetcolor(is_osc4 ? num : index, &r, &g, &b)) {
		fprintf(stderr, "erresc: failed to fetch %s color %d\n",
		        is_osc4 ? "osc4" : "osc",
		        is_osc4 ? num : index);
		return;
	}

	n = snprintf(buf, sizeof buf, "\033]%s%d;rgb:%02x%02x/%02x%02x/%02x%02x\007",
	             is_osc4 ? "4;" : "", num, r, r, g, g, b, b);
	if (n < 0 || n >= sizeof(buf)) {
		fprintf(stderr, "error: %s while printing %s response\n",
		        n < 0 ? "snprintf failed" : "truncation occurred",
		        is_osc4 ? "osc4" : "osc");
	} else {
		ttywrite(buf, n, 1);
	}
}

void
strhandle(void)
{
	char *p = NULL, *dec;
	int j, narg, par;
	GraphicsCommandResult graphics;
	const struct { int idx; char *str; } osc_table[] = {
		{ defaultfg, "foreground" },
		{ defaultbg, "background" },
		{ defaultcs, "cursor" }
	};

	if (term.esc & ESC_STR_IGNORE) {
		term.esc &= ~(ESC_STR_END|ESC_STR|ESC_STR_IGNORE);
		return;
	}
	term.esc &= ~(ESC_STR_END|ESC_STR|ESC_STR_IGNORE);
	if (strescseq.type == '_' && strescseq.len && strescseq.buf[0] == 'G') {
		int cellwidth, cellheight;
		/* ST_GRAPHICS_DEBUG=1: commands that took 2 ms or more. */
		static int slowlog = -1;
		struct timespec begin, end;
		double ms;

		if (slowlog < 0)
			slowlog = getenv("ST_GRAPHICS_DEBUG") != NULL;
		if (slowlog)
			clock_gettime(CLOCK_MONOTONIC, &begin);
		xgetdimensions(NULL, NULL, &cellwidth, &cellheight);
		graphics_handle_apc(strescseq.buf, strescseq.len,
		    term.line[term.c.y], term.c.x, IS_SET(MODE_ALTSCREEN),
		    cellwidth, cellheight, term.row, tlineviewrowslow,
		    xgraphicsavailable(), &graphics);
		if (slowlog) {
			clock_gettime(CLOCK_MONOTONIC, &end);
			ms = (end.tv_sec - begin.tv_sec) * 1e3 +
			    (end.tv_nsec - begin.tv_nsec) / 1e6;
			if (ms >= 2)
				fprintf(stderr, "[st graphics] %.1f ms: %.*s (%zu bytes)\n",
				    ms, (int)MIN(strcspn(strescseq.buf, ";"), 60),
				    strescseq.buf, strescseq.len);
		}
		if (graphics.response_len)
			ttywrite(graphics.response, graphics.response_len, 0);
		if (graphics.move_cursor)
			tgraphicscursor(graphics.columns, graphics.rows);
		if (graphics.redraw)
			tfulldirt();
		return;
	}
	strparse();
	par = (narg = strescseq.narg) ? atoi(strescseq.args[0]) : 0;

	switch (strescseq.type) {
	case ']': /* OSC -- Operating System Command */
		switch (par) {
		case 0:
			if (narg > 1) {
				xsettitle(strescseq.args[1]);
				xseticontitle(strescseq.args[1]);
			}
			return;
		case 1:
			if (narg > 1)
				xseticontitle(strescseq.args[1]);
			return;
		case 2:
			if (narg > 1)
				xsettitle(strescseq.args[1]);
			return;
		case 52: /* manipulate selection data */
			if (narg > 2 && allowwindowops) {
				dec = base64dec(strescseq.args[2]);
				if (dec) {
					xsetsel(dec);
					xclipcopy();
				} else {
					fprintf(stderr, "erresc: invalid base64\n");
				}
			}
			return;
		case 5522: /* Kitty clipboard read request */
			if (narg == 3) {
				Clip5522Request request;
				if (clip5522_parse_read(strescseq.args[1], strescseq.args[2], &request)) {
					xclip5522read(&request);
					clip5522_request_free(&request);
				} else {
					osc5522_error();
				}
			} else {
				osc5522_error();
			}
			return;
		case 10: /* set dynamic VT100 text foreground color */
		case 11: /* set dynamic VT100 text background color */
		case 12: /* set dynamic text cursor color */
			if (narg < 2)
				break;
			p = strescseq.args[1];
			if ((j = par - 10) < 0 || j >= LEN(osc_table))
				break; /* shouldn't be possible */

			if (!strcmp(p, "?")) {
				osc_color_response(par, osc_table[j].idx, 0);
			} else if (xsetcolorname(osc_table[j].idx, p)) {
				fprintf(stderr, "erresc: invalid %s color: %s\n",
				        osc_table[j].str, p);
			} else {
				tfulldirt();
			}
			return;
		case 4: /* color set */
			if (narg < 3)
				break;
			p = strescseq.args[2];
			/* FALLTHROUGH */
		case 104: /* color reset */
			j = (narg > 1) ? atoi(strescseq.args[1]) : -1;

			if (p && !strcmp(p, "?")) {
				osc_color_response(j, 0, 1);
			} else if (xsetcolorname(j, p)) {
				if (par == 104 && narg <= 1) {
					xloadcols();
					return; /* color reset without parameter */
				}
				fprintf(stderr, "erresc: invalid color j=%d, p=%s\n",
				        j, p ? p : "(null)");
			} else {
				/*
				 * TODO if defaultbg color is changed, borders
				 * are dirty
				 */
				tfulldirt();
			}
			return;
		case 110: /* reset dynamic VT100 text foreground color */
		case 111: /* reset dynamic VT100 text background color */
		case 112: /* reset dynamic text cursor color */
			if (narg != 1)
				break;
			if ((j = par - 110) < 0 || j >= LEN(osc_table))
				break; /* shouldn't be possible */
			if (xsetcolorname(osc_table[j].idx, NULL)) {
				fprintf(stderr, "erresc: %s color not found\n", osc_table[j].str);
			} else {
				tfulldirt();
			}
			return;
		case 777: /* st custom: vim-mode and cursor notifications */
			if (narg >= 3 && !strcmp(strescseq.args[1], "vim-mode")) {
				if (!strcmp(strescseq.args[2], "enter"))
					vimnav_enter();
				else if (!strcmp(strescseq.args[2], "exit"))
					vimnav_exit();
			} else if (narg >= 3 && !strcmp(strescseq.args[1], "cursor")) {
				/* zsh reports cursor position: \033]777;cursor;POS\a */
				int pos = atoi(strescseq.args[2]);
				vimnav_set_zsh_cursor(pos);
			} else if (narg >= 3 && !strcmp(strescseq.args[1], "visual")) {
				/* zsh reports visual mode state */
				if (!strcmp(strescseq.args[2], "end")) {
					vimnav_set_zsh_visual(0, 0, 0);
				} else if (narg >= 5 && !strcmp(strescseq.args[2], "start")) {
					/* \033]777;visual;start;ANCHOR;TYPE\a (TYPE: char or line) */
					int anchor = atoi(strescseq.args[3]);
					int line_mode = !strcmp(strescseq.args[4], "line");
					vimnav_set_zsh_visual(1, anchor, line_mode);
				}
			} else if (narg >= 3 && !strcmp(strescseq.args[1], "mouseshape")) {
				/* App-controlled mouse cursor shape:
				 * \033]777;mouseshape;text\a     →  xterm I-beam (0)
				 * \033]777;mouseshape;pointer\a  →  left_ptr    (1)
				 * \033]777;mouseshape;hand\a     →  hand2       (2) */
				int shape = 0;
					if (!strcmp(strescseq.args[2], "pointer")) shape = 1;
					else if (!strcmp(strescseq.args[2], "hand")) shape = 2;
					xsetmousecursor(shape);
				} else if (narg >= 3 && !strcmp(strescseq.args[1], "graphics-cells")) {
					xsetgraphicsmode(!strcmp(strescseq.args[2], "enter"));
				}
			return;
		case 778: /* st custom: SSH indicator */
			if (narg >= 3 && !strcmp(strescseq.args[1], "ssh")) {
				if (!strcmp(strescseq.args[2], "exit")) {
					sshind_hide();
					xresetmode();
				} else
					sshind_show(strescseq.args[2]);
			}
			return;
		case 2032: /* app-driven smooth scrolling offsets */
			smoothscroll_app_osc(narg, strescseq.args);
			tfulldirt();
			return;
		case 779: /* st custom: CWD reporting */
			if (narg > 1 && strescseq.args[1][0] != '\0') {
				if (debug_mode)
					fprintf(stderr, "OSC 779: cwd=%s\n",
						strescseq.args[1]);
				xsetcwd(strescseq.args[1]);
				persist_set_cwd(strescseq.args[1]);
			}
			return;
		case 780: /* st custom: command reporting */
			if (narg > 1 && strescseq.args[1][0] != '\0')
				persist_set_altcmd(strescseq.args[1]);
			return;
		}
		break;
	case 'k': /* old title set compatibility */
		xsettitle(strescseq.args[0]);
		return;
	case 'P': /* DCS -- Device Control String */
	case '_': /* APC -- Application Program Command */
	case '^': /* PM -- Privacy Message */
		return;
	}

	fprintf(stderr, "erresc: unknown str ");
	strdump();
}

static void
osc5522_error(void)
{
	static const char response[] = "\033]5522;type=read:status=EPERM\033\\";
	ttywrite(response, sizeof(response) - 1, 0);
}

void
strparse(void)
{
	int c;
	char *p = strescseq.buf;

	strescseq.narg = 0;
	strescseq.buf[strescseq.len] = '\0';

	if (*p == '\0')
		return;

	while (strescseq.narg < STR_ARG_SIZ) {
		strescseq.args[strescseq.narg++] = p;
		while ((c = *p) != ';' && c != '\0')
			++p;
		if (c == '\0')
			return;
		*p++ = '\0';
	}
}

void
strdump(void)
{
	size_t i;
	uint c;

	fprintf(stderr, "ESC%c", strescseq.type);
	for (i = 0; i < strescseq.len; i++) {
		c = strescseq.buf[i] & 0xff;
		if (c == '\0') {
			putc('\n', stderr);
			return;
		} else if (isprint(c)) {
			putc(c, stderr);
		} else if (c == '\n') {
			fprintf(stderr, "(\\n)");
		} else if (c == '\r') {
			fprintf(stderr, "(\\r)");
		} else if (c == 0x1b) {
			fprintf(stderr, "(\\e)");
		} else {
			fprintf(stderr, "(%02x)", c);
		}
	}
	fprintf(stderr, "ESC\\\n");
}

void
strreset(void)
{
	strescseq = (STREscape){
		.buf = xrealloc(strescseq.buf, STR_BUF_SIZ),
		.siz = STR_BUF_SIZ,
	};
}

void
sendbreak(const Arg *arg)
{
	if (tcsendbreak(cmdfd, 0))
		perror("Error sending break");
}

void
tprinter(char *s, size_t len)
{
	if (iofd != -1 && xwrite(iofd, s, len) < 0) {
		perror("Error writing to output file");
		close(iofd);
		iofd = -1;
	}
}

void
toggleprinter(const Arg *arg)
{
	term.mode ^= MODE_PRINT;
}

void
printscreen(const Arg *arg)
{
	tdump();
}

void
printsel(const Arg *arg)
{
	tdumpsel();
}

void
tdumpsel(void)
{
	char *ptr;

	if ((ptr = getsel())) {
		tprinter(ptr, strlen(ptr));
		free(ptr);
	}
}

void
tdumpline(int n)
{
	char buf[UTF_SIZ];
	const Glyph *bp, *end;

	bp = &term.line[n][0];
	end = &bp[MIN(tlinelen(n), term.col) - 1];
	if (bp != end || bp->u != ' ') {
		for ( ; bp <= end; ++bp)
			tprinter(buf, utf8encode(bp->u, buf));
	}
	tprinter("\n", 1);
}

void
tdump(void)
{
	int i;

	for (i = 0; i < term.row; ++i)
		tdumpline(i);
}

void
tputtab(int n)
{
	uint x = term.c.x;

	if (n > 0) {
		while (x < term.col && n--)
			for (++x; x < term.col && !term.tabs[x]; ++x)
				/* nothing */ ;
	} else if (n < 0) {
		while (x > 0 && n++)
			for (--x; x > 0 && !term.tabs[x]; --x)
				/* nothing */ ;
	}
	term.c.x = LIMIT(x, 0, term.col-1);
}

void
tdefutf8(char ascii)
{
	if (ascii == 'G')
		term.mode |= MODE_UTF8;
	else if (ascii == '@')
		term.mode &= ~MODE_UTF8;
}

void
tdeftran(char ascii)
{
	static char cs[] = "0B";
	static int vcs[] = {CS_GRAPHIC0, CS_USA};
	char *p;

	if (!ascii || (p = strchr(cs, ascii)) == NULL) {
		fprintf(stderr, "esc unhandled charset: ESC ( %c\n", ascii);
	} else {
		term.trantbl[term.icharset] = vcs[p - cs];
	}
}

void
tdectest(char c)
{
	int x, y;

	if (c == '8') { /* DEC screen alignment test. */
		for (x = 0; x < term.col; ++x) {
			for (y = 0; y < term.row; ++y)
				tsetchar('E', &term.c.attr, x, y);
		}
	}
}

void
tstrsequence(uchar c)
{
	switch (c) {
	case 0x90:   /* DCS -- Device Control String */
		c = 'P';
		break;
	case 0x9f:   /* APC -- Application Program Command */
		c = '_';
		break;
	case 0x9e:   /* PM -- Privacy Message */
		c = '^';
		break;
	case 0x9d:   /* OSC -- Operating System Command */
		c = ']';
		break;
	}
	strreset();
	strescseq.type = c;
	term.esc &= ~ESC_STR_IGNORE;
	term.esc |= ESC_STR;
}

void
tcontrolcode(uchar ascii)
{
	switch (ascii) {
	case '\t':   /* HT */
		tputtab(1);
		return;
	case '\b':   /* BS */
		tmoveto(term.c.x-1, term.c.y);
		return;
	case '\r':   /* CR */
		tmoveto(0, term.c.y);
		return;
	case '\f':   /* LF */
	case '\v':   /* VT */
	case '\n':   /* LF */
		/* go to first col if the mode is set */
		tnewline(IS_SET(MODE_CRLF));
		return;
	case '\a':   /* BEL */
		if (term.esc & ESC_STR_END) {
			/* backwards compatibility to xterm */
			strhandle();
		} else {
			xbell();
		}
		break;
	case '\033': /* ESC */
		csireset();
		term.esc &= ~(ESC_CSI|ESC_ALTCHARSET|ESC_TEST);
		term.esc |= ESC_START;
		return;
	case '\016': /* SO (LS1 -- Locking shift 1) */
	case '\017': /* SI (LS0 -- Locking shift 0) */
		term.charset = 1 - (ascii - '\016');
		return;
	case '\032': /* SUB */
		tsetchar('?', &term.c.attr, term.c.x, term.c.y);
		/* FALLTHROUGH */
	case '\030': /* CAN */
		csireset();
		break;
	case '\005': /* ENQ (IGNORED) */
	case '\000': /* NUL (IGNORED) */
	case '\021': /* XON (IGNORED) */
	case '\023': /* XOFF (IGNORED) */
	case 0177:   /* DEL (IGNORED) */
		return;
	case 0x80:   /* TODO: PAD */
	case 0x81:   /* TODO: HOP */
	case 0x82:   /* TODO: BPH */
	case 0x83:   /* TODO: NBH */
	case 0x84:   /* TODO: IND */
		break;
	case 0x85:   /* NEL -- Next line */
		tnewline(1); /* always go to first col */
		break;
	case 0x86:   /* TODO: SSA */
	case 0x87:   /* TODO: ESA */
		break;
	case 0x88:   /* HTS -- Horizontal tab stop */
		term.tabs[term.c.x] = 1;
		break;
	case 0x89:   /* TODO: HTJ */
	case 0x8a:   /* TODO: VTS */
	case 0x8b:   /* TODO: PLD */
	case 0x8c:   /* TODO: PLU */
	case 0x8d:   /* TODO: RI */
	case 0x8e:   /* TODO: SS2 */
	case 0x8f:   /* TODO: SS3 */
	case 0x91:   /* TODO: PU1 */
	case 0x92:   /* TODO: PU2 */
	case 0x93:   /* TODO: STS */
	case 0x94:   /* TODO: CCH */
	case 0x95:   /* TODO: MW */
	case 0x96:   /* TODO: SPA */
	case 0x97:   /* TODO: EPA */
	case 0x98:   /* TODO: SOS */
	case 0x99:   /* TODO: SGCI */
		break;
	case 0x9a:   /* DECID -- Identify Terminal */
		ttywrite(vtiden, strlen(vtiden), 0);
		break;
	case 0x9b:   /* TODO: CSI */
	case 0x9c:   /* TODO: ST */
		break;
	case 0x90:   /* DCS -- Device Control String */
	case 0x9d:   /* OSC -- Operating System Command */
	case 0x9e:   /* PM -- Privacy Message */
	case 0x9f:   /* APC -- Application Program Command */
		tstrsequence(ascii);
		return;
	}
	/* only CAN, SUB, \a and C1 chars interrupt a sequence */
	term.esc &= ~(ESC_STR_END|ESC_STR|ESC_STR_IGNORE);
}

/*
 * returns 1 when the sequence is finished and it hasn't to read
 * more characters for this sequence, otherwise 0
 */
int
eschandle(uchar ascii)
{
	switch (ascii) {
	case '[':
		term.esc |= ESC_CSI;
		return 0;
	case '#':
		term.esc |= ESC_TEST;
		return 0;
	case '%':
		term.esc |= ESC_UTF8;
		return 0;
	case 'P': /* DCS -- Device Control String */
	case '_': /* APC -- Application Program Command */
	case '^': /* PM -- Privacy Message */
	case ']': /* OSC -- Operating System Command */
	case 'k': /* old title set compatibility */
		tstrsequence(ascii);
		return 0;
	case 'n': /* LS2 -- Locking shift 2 */
	case 'o': /* LS3 -- Locking shift 3 */
		term.charset = 2 + (ascii - 'n');
		break;
	case '(': /* GZD4 -- set primary charset G0 */
	case ')': /* G1D4 -- set secondary charset G1 */
	case '*': /* G2D4 -- set tertiary charset G2 */
	case '+': /* G3D4 -- set quaternary charset G3 */
		term.icharset = ascii - '(';
		term.esc |= ESC_ALTCHARSET;
		return 0;
	case 'D': /* IND -- Linefeed */
		if (term.c.y == term.bot) {
			tscrollup(term.top, 1, 1);
		} else {
			tmoveto(term.c.x, term.c.y+1);
		}
		break;
	case 'E': /* NEL -- Next line */
		tnewline(1); /* always go to first col */
		break;
	case 'H': /* HTS -- Horizontal tab stop */
		term.tabs[term.c.x] = 1;
		break;
	case 'M': /* RI -- Reverse index */
		if (term.c.y == term.top) {
			tscrolldown(term.top, 1, 1);
		} else {
			tmoveto(term.c.x, term.c.y-1);
		}
		break;
	case 'Z': /* DECID -- Identify Terminal */
		ttywrite(vtiden, strlen(vtiden), 0);
		break;
	case 'c': /* RIS -- Reset to initial state */
		treset();
		resettitle();
		xloadcols();
		xresetmode();
		break;
	case '=': /* DECPAM -- Application keypad */
		xsetmode(1, MODE_APPKEYPAD);
		break;
	case '>': /* DECPNM -- Normal keypad */
		xsetmode(0, MODE_APPKEYPAD);
		break;
	case '7': /* DECSC -- Save Cursor */
		tcursor(CURSOR_SAVE);
		break;
	case '8': /* DECRC -- Restore Cursor */
		tcursor(CURSOR_LOAD);
		break;
	case '\\': /* ST -- String Terminator */
		if (term.esc & ESC_STR_END)
			strhandle();
		break;
	default:
		fprintf(stderr, "erresc: unknown sequence ESC 0x%02X '%c'\n",
			(uchar) ascii, isprint(ascii)? ascii:'.');
		break;
	}
	return 1;
}

void
tputc(Rune u)
{
	char c[UTF_SIZ];
	int control;
	int width, len;
	Glyph *gp;

	control = ISCONTROL(u);
	if (u < 127 || !IS_SET(MODE_UTF8)) {
		c[0] = u;
		width = len = 1;
	} else {
		len = 0;
		if (!control && (width = wcwidth(u)) == -1)
			width = 1;
	}

	if (IS_SET(MODE_PRINT)) {
		if (len == 0)
			len = utf8encode(u, c);
		tprinter(c, len);
	}

	/*
	 * STR sequence must be checked before anything else
	 * because it uses all following characters until it
	 * receives a ESC, a SUB, a ST or any other C1 control
	 * character.
	 */
	if (term.esc & ESC_STR) {
		if (u == '\a' || u == 030 || u == 032 || u == 033 ||
		   ISCONTROLC1(u)) {
			term.esc &= ~(ESC_START|ESC_STR);
			term.esc |= ESC_STR_END;
			goto check_control_code;
		}
		if (term.esc & ESC_STR_IGNORE)
			return;
		if (len == 0)
			len = utf8encode(u, c);
		if (strescseq.type == '_' && strescseq.len > 0 &&
		    strescseq.buf[0] == 'G' &&
		    strescseq.len + len > GRAPHICS_APC_MAX) {
			term.esc |= ESC_STR_IGNORE;
			return;
		}

		if (strescseq.len+len >= strescseq.siz) {
			/*
			 * Here is a bug in terminals. If the user never sends
			 * some code to stop the str or esc command, then st
			 * will stop responding. But this is better than
			 * silently failing with unknown characters. At least
			 * then users will report back.
			 *
			 * In the case users ever get fixed, here is the code:
			 */
			/*
			 * term.esc = 0;
			 * strhandle();
			 */
			if (strescseq.siz > (SIZE_MAX - UTF_SIZ) / 2)
				return;
			strescseq.siz *= 2;
			strescseq.buf = xrealloc(strescseq.buf, strescseq.siz);
		}

		memmove(&strescseq.buf[strescseq.len], c, len);
		strescseq.len += len;
		return;
	}

check_control_code:
	/*
	 * Actions of control codes must be performed as soon they arrive
	 * because they can be embedded inside a control sequence, and
	 * they must not cause conflicts with sequences.
	 */
	if (control) {
		/* in UTF-8 mode ignore handling C1 control characters */
		if (IS_SET(MODE_UTF8) && ISCONTROLC1(u))
			return;
		tcontrolcode(u);
		/*
		 * control codes are not shown ever
		 */
		if (!term.esc)
			term.lastc = 0;
		return;
	} else if (term.esc & ESC_START) {
		if (term.esc & ESC_CSI) {
			csiescseq.buf[csiescseq.len++] = u;
			if (BETWEEN(u, 0x40, 0x7E)
					|| csiescseq.len >= \
					sizeof(csiescseq.buf)-1) {
				term.esc = 0;
				csiparse();
				csihandle();
			}
			return;
		} else if (term.esc & ESC_UTF8) {
			tdefutf8(u);
		} else if (term.esc & ESC_ALTCHARSET) {
			tdeftran(u);
		} else if (term.esc & ESC_TEST) {
			tdectest(u);
		} else {
			if (!eschandle(u))
				return;
			/* sequence already finished */
		}
		term.esc = 0;
		/*
		 * All characters which form part of a sequence are not
		 * printed
		 */
		return;
	}
#ifdef ST_NATIVE_MACOS
	if (u == MACOS_TEXT_PRESENTATION_SELECTOR ||
	    u == MACOS_EMOJI_PRESENTATION_SELECTOR) {
		int column = macos_apply_presentation_selector(
		    term.line[term.c.y], term.col, term.c.x,
		    term.c.state & CURSOR_WRAPNEXT, u);
		if (column >= 0) {
			if (u == MACOS_EMOJI_PRESENTATION_SELECTOR &&
			    !(term.c.state & CURSOR_WRAPNEXT) &&
			    term.c.x == column + 1 &&
			    macos_expand_emoji_width(term.line[term.c.y],
			    term.col, column)) {
				if (column + 2 < term.col)
					tmoveto(column + 2, term.c.y);
				else {
					term.c.x = column;
					term.c.state |= CURSOR_WRAPNEXT;
				}
			}
			term.dirty[term.c.y] = 1;
		}
		return;
	}
#endif
	if (selected(term.c.x, term.c.y))
		selclear();

	gp = &term.line[term.c.y][term.c.x];
	if (IS_SET(MODE_WRAP) && (term.c.state & CURSOR_WRAPNEXT)) {
		gp->mode |= ATTR_WRAP;
		tnewline(1);
		gp = &term.line[term.c.y][term.c.x];
	}

	if (IS_SET(MODE_INSERT) && term.c.x+width < term.col) {
		memmove(gp+width, gp, (term.col - term.c.x - width) * sizeof(Glyph));
		gp->mode &= ~ATTR_WIDE;
	}

	if (term.c.x+width > term.col) {
		if (IS_SET(MODE_WRAP))
			tnewline(1);
		else
			tmoveto(term.col - width, term.c.y);
		gp = &term.line[term.c.y][term.c.x];
	}

	tsetchar(u, &term.c.attr, term.c.x, term.c.y);
	term.lastc = u;

	if (width == 2) {
		gp->mode |= ATTR_WIDE;
		if (term.c.x+1 < term.col) {
			if (gp[1].mode == ATTR_WIDE && term.c.x+2 < term.col) {
				gp[2].u = ' ';
				gp[2].mode &= ~ATTR_WDUMMY;
			}
			gp[1].u = '\0';
			gp[1].mode = ATTR_WDUMMY;
		}
	}
	if (term.c.x+width < term.col) {
		tmoveto(term.c.x+width, term.c.y);
	} else {
		term.c.state |= CURSOR_WRAPNEXT;
	}
}

static int
tfastcsi(const char *s, int n, int *used)
{
	int i = 2, a = 0, b = 0, any = 0;

	if (n < 3 || s[0] != '\033' || s[1] != '[')
		return 0;
	for (; i < n && BETWEEN(s[i], '0', '9'); i++) {
		any = 1;
		a = MIN(9999, a * 10 + s[i] - '0');
	}
	if (i >= n)
		return 0;
	if (s[i] == 'H' && !any) {
		tmoveato(0, 0);
		*used = i + 1;
		return 1;
	}
	if (s[i] == 'm') {
		if (!any || a == 0) {
			term.c.attr.mode &= ~(ATTR_BOLD | ATTR_FAINT | ATTR_ITALIC |
			                      ATTR_UNDERLINE | ATTR_BLINK | ATTR_REVERSE |
			                      ATTR_INVISIBLE | ATTR_STRUCK);
			term.c.attr.fg = defaultfg;
			term.c.attr.bg = defaultbg;
			*used = i + 1;
			return 1;
		}
		if (BETWEEN(a, 30, 37)) {
			term.c.attr.fg = a - 30;
			*used = i + 1;
			return 1;
		}
		return 0;
	}
	if (s[i] != ';' || !any)
		return 0;
	for (i++, any = 0; i < n && BETWEEN(s[i], '0', '9'); i++) {
		any = 1;
		b = MIN(9999, b * 10 + s[i] - '0');
	}
	if (!any || i >= n || s[i] != 'H')
		return 0;
	tmoveato(b - 1, a - 1);
	*used = i + 1;
	return 1;
}

static int
tputcfastascii(uchar u)
{
	Glyph *gp;

	if (unlikely(!BETWEEN(u, 0x20, 0x7e) || term.esc || IS_SET(MODE_PRINT) ||
	    IS_SET(MODE_INSERT) || term.trantbl[term.charset] != CS_USA))
		return 0;

	if (sel.ob.x != -1 && selected(term.c.x, term.c.y))
		selclear();

	gp = &term.line[term.c.y][term.c.x];
	if (IS_SET(MODE_WRAP) && (term.c.state & CURSOR_WRAPNEXT)) {
		gp->mode |= ATTR_WRAP;
		tnewline(1);
		gp = &term.line[term.c.y][term.c.x];
	}

	if (gp->mode & ATTR_WIDE) {
		if (term.c.x + 1 < term.col) {
			gp[1].u = ' ';
			gp[1].mode &= ~ATTR_WDUMMY;
		}
	} else if (gp->mode & ATTR_WDUMMY) {
		if (term.c.x > 0) {
			gp[-1].u = ' ';
			gp[-1].mode &= ~ATTR_WIDE;
		}
	}

	term.dirty[term.c.y] = 1;
	*gp = term.c.attr;
	gp->u = u;
	term.lastc = u;
	if (term.c.x + 1 < term.col) {
		term.c.state &= ~CURSOR_WRAPNEXT;
		term.c.x++;
	} else {
		term.c.state |= CURSOR_WRAPNEXT;
	}
	return 1;
}

static int
tfastcursorop(const char *s, int n, int *used)
{
	int i = 2, row = 0, col = 0, color;
	uchar ch;

	if (n < 14 || s[0] != '\033' || s[1] != '[' || term.esc ||
	    IS_SET(MODE_PRINT) || IS_SET(MODE_INSERT) ||
	    term.trantbl[term.charset] != CS_USA || sel.ob.x != -1 ||
	    term.c.attr.bg != defaultbg || term.c.attr.mode != ATTR_NULL)
		return 0;
	for (; i < n && BETWEEN(s[i], '0', '9'); i++)
		row = MIN(9999, row * 10 + s[i] - '0');
	if (i >= n || s[i++] != ';')
		return 0;
	for (; i < n && BETWEEN(s[i], '0', '9'); i++)
		col = MIN(9999, col * 10 + s[i] - '0');
	if (i + 8 > n || s[i++] != 'H' || s[i++] != '\033' || s[i++] != '[' ||
	    s[i++] != '3' || !BETWEEN(s[i], '0', '7'))
		return 0;
	color = s[i++] - '0';
	if (s[i++] != 'm' || !BETWEEN((uchar)s[i], 0x20, 0x7e))
		return 0;
	ch = s[i++];
	if (i + 4 > n || s[i] != '\033' || s[i+1] != '[' ||
	    s[i+2] != '0' || s[i+3] != 'm')
		return 0;
	tmoveato(col - 1, row - 1);
	term.c.attr.fg = color;
	tputcfastascii(ch);
	term.c.attr.fg = defaultfg;
	*used = i + 4;
	return 1;
}

/* Append a run of printable ASCII to the control string being collected:
 * the same as tputc() for each byte, without its per-byte dispatch.  Image
 * and video payloads are base64, megabytes per second of it. */
static int
tstrputascii(const char *buf, int buflen)
{
	int len = 0;

	if (!(term.esc & ESC_STR) || IS_SET(MODE_PRINT))
		return 0;
	while (len < buflen && BETWEEN((uchar)buf[len], 0x20, 0x7e))
		len++;
	if (len < 2 || (term.esc & ESC_STR_IGNORE))
		return len;
	if (strescseq.type == '_' && (strescseq.len ? strescseq.buf[0] :
	    buf[0]) == 'G' && strescseq.len + len > GRAPHICS_APC_MAX) {
		term.esc |= ESC_STR_IGNORE;
		return len;
	}
	if (strescseq.len + len >= strescseq.siz) {
		size_t siz = strescseq.siz;
		while (strescseq.len + len >= siz) {
			if (siz > (SIZE_MAX - UTF_SIZ) / 2)
				return len;
			siz *= 2;
		}
		strescseq.buf = xrealloc(strescseq.buf, siz);
		strescseq.siz = siz;
	}
	memcpy(&strescseq.buf[strescseq.len], buf, len);
	strescseq.len += len;
	return len;
}

int
twrite(const char *buf, int buflen, int show_ctrl)
{
	int charsize;
	Rune u;
	int n, used, gpu = xgpuenabled();

	for (n = 0; n < buflen; n += charsize) {
		if (!show_ctrl && (term.esc & ESC_STR) &&
		    (used = tstrputascii(buf + n, buflen - n)) >= 2) {
			charsize = used;
			continue;
		}
		if (gpu && !show_ctrl && buf[n] == '\033' &&
		    tfastcursorop(buf + n, buflen - n, &used)) {
			charsize = used;
			continue;
		}
		if (!show_ctrl && term.esc == 0 && buf[n] == '\033' &&
		    !IS_SET(MODE_PRINT) && tfastcsi(buf + n, buflen - n, &used)) {
			charsize = used;
			continue;
		}
		if (gpu && !show_ctrl && tputcfastascii((uchar)buf[n])) {
			charsize = 1;
			continue;
		}
		if (IS_SET(MODE_UTF8)) {
			/* process a complete utf8 char */
			if (!(buf[n] & 0x80)) {
				u = buf[n];
				charsize = 1;
			} else {
				charsize = utf8decode(buf + n, &u, buflen - n);
			}
			if (charsize == 0)
				break;
		} else {
			u = buf[n] & 0xFF;
			charsize = 1;
		}
		if (show_ctrl && ISCONTROL(u)) {
			if (u & 0x80) {
				u &= 0x7f;
				tputc('^');
				tputc('[');
			} else if (u != '\n' && u != '\r' && u != '\t') {
				u ^= 0x40;
				tputc('^');
			}
		}
		tputc(u);
	}
	return n;
}

typedef struct {
	Line *buf;
	int cap;
	int len;
	int head;
	long long total;
} ReflowBuf;

typedef struct {
	Line line;
	int offset;
} ReflowSource;

static Glyph
blankglyph(void)
{
	Glyph g = term.c.attr;

	g.mode = ATTR_NULL;
	g.fg = defaultfg;
	g.bg = defaultbg;
	g.u = ' ';
	return g;
}

static Line
newlineblank(int col)
{
	Line line;
	Glyph g;
	int i;

	line = xmalloc(col * sizeof(Glyph));
	g = blankglyph();
	for (i = 0; i < col; i++)
		line[i] = g;
	return line;
}

static int
linelenwidth(Line line, int col)
{
	int i = col;

	if (col <= 0)
		return 0;
	if (line[col - 1].mode & ATTR_WRAP)
		return col;
	while (i > 0 && line[i - 1].u == ' ')
		--i;
	return i;
}

static int
linehascontent(Line line, int col)
{
	int i;

	if (line[col - 1].mode & ATTR_WRAP)
		return 1;
	for (i = 0; i < col; i++)
		if (line[i].u != ' ')
			return 1;
	return 0;
}

static void
rfinit(ReflowBuf *rf, int cap)
{
	int i;

	rf->buf = xmalloc(MAX(cap, 1) * sizeof(Line));
	rf->cap = cap;
	rf->len = 0;
	rf->head = 0;
	rf->total = 0;
	for (i = 0; i < MAX(cap, 1); i++)
		rf->buf[i] = NULL;
}

static void
rffree(ReflowBuf *rf)
{
	int i;

	for (i = 0; i < rf->len; i++) {
		Line line = rf->buf[(rf->head + i) % rf->cap];
		if (line)
			graphics_recycle_line(line);
		free(line);
	}
	free(rf->buf);
}

static void
rfpush(ReflowBuf *rf, Line line)
{
	int p;

	if (rf->cap <= 0) {
		free(line);
		return;
	}
	if (rf->len < rf->cap) {
		p = (rf->head + rf->len) % rf->cap;
		rf->len++;
	} else {
		p = rf->head;
		graphics_recycle_line(rf->buf[p]);
		free(rf->buf[p]);
		rf->head = (rf->head + 1) % rf->cap;
	}
	rf->buf[p] = line;
	rf->total++;
}

static Line
rfget(ReflowBuf *rf, long long idx)
{
	long long first = rf->total - rf->len;

	if (idx < first || idx >= rf->total)
		return NULL;
	return rf->buf[(rf->head + (int)(idx - first)) % rf->cap];
}

static Line
graphicsrfget(void *context, long long idx)
{
	return rfget(context, idx);
}

static void
logicalappend(Glyph **logical, int *len, int *cap, Line src, int n)
{
	int oldlen = *len, i;

	if (n <= 0)
		return;
	if (*len + n > *cap) {
		*cap = MAX(*len + n, MAX(*cap * 2, 64));
		*logical = xrealloc(*logical, *cap * sizeof(Glyph));
	}
	memcpy(*logical + *len, src, n * sizeof(Glyph));
	*len += n;
	for (i = oldlen; i < *len; i++)
		(*logical)[i].mode &= ~ATTR_WRAP;
}

static void
logicalpad(Glyph **logical, int *len, int *cap, int n)
{
	Glyph g;
	int i;

	if (n <= *len)
		return;
	if (n > *cap) {
		*cap = MAX(n, MAX(*cap * 2, 64));
		*logical = xrealloc(*logical, *cap * sizeof(Glyph));
	}
	g = blankglyph();
	for (i = *len; i < n; i++)
		(*logical)[i] = g;
	*len = n;
}

static void
reflowlogical(ReflowBuf *rf, Glyph *logical, int logical_len, int newcol,
              int cursor_in_line, int cursor_off, long long *cursor_abs,
              int *cursor_x)
{
	long long first = rf->total;
	int off, n, i;
	Line line;

	if (cursor_in_line && cursor_off >= logical_len)
		logical_len = cursor_off + 1;

	if (logical_len == 0) {
		rfpush(rf, newlineblank(newcol));
		if (cursor_in_line) {
			*cursor_abs = first;
			*cursor_x = MIN(cursor_off, newcol - 1);
		}
		return;
	}

	for (off = 0; off < logical_len; off += n) {
		n = MIN(newcol, logical_len - off);
		/* Do not split a wide glyph across a newly wrapped row. */
		if (n > 1 && n == newcol && off + n < logical_len &&
		    (logical[off + n - 1].mode & ATTR_WIDE) &&
		    (logical[off + n].mode & ATTR_WDUMMY))
			n--;
		line = newlineblank(newcol);
		memcpy(line, logical + off, n * sizeof(Glyph));
		for (i = 0; i < n; i++)
			line[i].mode &= ~ATTR_WRAP;
		if (off + n < logical_len)
			line[newcol - 1].mode |= ATTR_WRAP;
		rfpush(rf, line);
	}

	if (cursor_in_line) {
		*cursor_abs = first + cursor_off / newcol;
		*cursor_x = cursor_off % newcol;
	}
}

static void
resizealt(Line *oldalt, int oldrow, int oldcol, int newrow, int newcol)
{
	Line *newalt;
	int i, n;

	newalt = xmalloc(newrow * sizeof(Line));
	for (i = 0; i < newrow; i++) {
		newalt[i] = newlineblank(newcol);
		if (i < oldrow && oldalt && oldalt[i]) {
			n = MIN(oldcol, newcol);
			memcpy(newalt[i], oldalt[i], n * sizeof(Glyph));
			if (newcol < oldcol)
				newalt[i][newcol - 1].mode &= ~ATTR_WRAP;
			graphics_reanchor_line(oldalt[i], newalt[i]);
		}
	}
	for (i = newrow; i < oldrow; i++)
		graphics_recycle_line(oldalt[i]);
	for (i = 0; i < oldrow; i++)
		free(oldalt[i]);
	free(oldalt);
	term.alt = newalt;
}

static int
tresize_reflow(int newcol, int newrow)
{
	int oldrow = term.row, oldcol = term.col;
	Line *oldline = term.line, *oldalt = term.alt;
	Line oldhist[HISTSIZE];
	int oldhisti = term.histi, oldhistn = term.histn, oldscr = term.scr;
	int i, y, idx, save_end, last_content, wrapped, append_len;
	int logical_len = 0, logical_cap = 0, cursor_in_line = 0, cursor_off = 0;
	int cursor_x = term.c.x, hist_count, screen_count, screen_y;
	int *oldtabs = term.tabs;
	long long cursor_abs = -1, screen_start, hist_start, outidx;
	Glyph *logical = NULL;
	ReflowSource *sources = NULL;
	int source_len = 0, source_cap = 0;
	ReflowBuf rf;
	TCursor c = term.c;

	if (newcol < 1 || newrow < 1 || oldrow < 1 || oldcol < 1)
		return 0;
	if (IS_SET(MODE_ALTSCREEN))
		return 0;

	if (sel.ob.x != -1)
		selclear();
	for (i = 0; i < HISTSIZE; i++)
		oldhist[i] = term.hist[i];

	rfinit(&rf, HISTSIZE + newrow);

	#define ADD_SOURCE(src) do { \
		if (source_len == source_cap) { \
			source_cap = source_cap ? source_cap * 2 : 8; \
			sources = xrealloc(sources, source_cap * sizeof(*sources)); \
		} \
		sources[source_len++] = (ReflowSource){(src), logical_len}; \
	} while (0)
	#define FLUSH_LOGICAL() do { \
		long long reflow_first = rf.total; \
		logicalpad(&logical, &logical_len, &logical_cap, \
		           cursor_in_line ? cursor_off + 1 : logical_len); \
		reflowlogical(&rf, logical, logical_len, newcol, cursor_in_line, \
		              cursor_off, &cursor_abs, &cursor_x); \
		for (int source_i = 0; source_i < source_len; source_i++) \
			graphics_reflow_line(sources[source_i].line, \
			    sources[source_i].offset, newcol, reflow_first, \
			    graphicsrfget, &rf); \
		logical_len = 0; \
		source_len = 0; \
		cursor_in_line = 0; \
		cursor_off = 0; \
	} while (0)

	/* History, oldest to newest. */
	for (i = 0; i < oldhistn; i++) {
		idx = (oldhisti - oldhistn + 1 + i + HISTSIZE) % HISTSIZE;
		wrapped = oldhist[idx][oldcol - 1].mode & ATTR_WRAP;
		append_len = wrapped ? oldcol : linelenwidth(oldhist[idx], oldcol);
		append_len = MAX(append_len, graphics_line_extent(oldhist[idx]));
		ADD_SOURCE(oldhist[idx]);
		logicalappend(&logical, &logical_len, &logical_cap, oldhist[idx], append_len);
		if (!wrapped)
			FLUSH_LOGICAL();
	}

	/* Only preserve meaningful screen rows; blank rows after the cursor are
	 * recreated below, instead of pushing the prompt out of view on resize. */
	last_content = -1;
	for (y = oldrow - 1; y >= 0; y--) {
		if (linehascontent(oldline[y], oldcol) ||
		    graphics_line_extent(oldline[y]) > 0) {
			last_content = y;
			break;
		}
	}
	save_end = MAX(c.y + 1, last_content + 1);
	LIMIT(save_end, 1, oldrow);

	for (y = 0; y < save_end; y++) {
		wrapped = oldline[y][oldcol - 1].mode & ATTR_WRAP;
		append_len = wrapped ? oldcol : linelenwidth(oldline[y], oldcol);
		append_len = MAX(append_len, graphics_line_extent(oldline[y]));
		ADD_SOURCE(oldline[y]);
		if (y == c.y) {
			cursor_in_line = 1;
			cursor_off = logical_len + c.x;
		}
		logicalappend(&logical, &logical_len, &logical_cap, oldline[y], append_len);
		if (!wrapped)
			FLUSH_LOGICAL();
	}
	if (logical_len > 0 || cursor_in_line)
		FLUSH_LOGICAL();
	#undef ADD_SOURCE
	#undef FLUSH_LOGICAL
	free(logical);
	free(sources);

	/* Allocate a fresh primary screen at the new width.  History slots stay
	 * NULL until they actually contain scrollback; eagerly allocating all 32K
	 * rows makes every wide terminal consume hundreds of MiB. */
	term.line = xmalloc(newrow * sizeof(Line));
	for (y = 0; y < newrow; y++)
		term.line[y] = newlineblank(newcol);
	for (i = 0; i < HISTSIZE; i++)
		term.hist[i] = NULL;

	if (rf.total > newrow) {
		screen_start = rf.total - newrow;
		screen_count = newrow;
		hist_count = MIN((int)screen_start, HISTSIZE);
		hist_start = screen_start - hist_count;
	} else {
		screen_start = 0;
		screen_count = (int)rf.total;
		hist_count = 0;
		hist_start = 0;
	}

	for (i = 0; i < hist_count; i++) {
		outidx = hist_start + i;
		idx = i;
		term.hist[idx] = rfget(&rf, outidx);
		if (term.hist[idx])
			rf.buf[(rf.head + (int)(outidx - (rf.total - rf.len))) % rf.cap] = NULL;
		else
			term.hist[idx] = newlineblank(newcol);
	}
	term.histn = hist_count;
	term.histi = hist_count > 0 ? hist_count - 1 : 0;

	for (i = 0; i < screen_count; i++) {
		outidx = screen_start + i;
		screen_y = i;
		free(term.line[screen_y]);
		term.line[screen_y] = rfget(&rf, outidx);
		if (term.line[screen_y])
			rf.buf[(rf.head + (int)(outidx - (rf.total - rf.len))) % rf.cap] = NULL;
		else
			term.line[screen_y] = newlineblank(newcol);
	}

	/* Resize the alternate screen without reflowing it. */
	resizealt(oldalt, oldrow, oldcol, newrow, newcol);

	term.dirty = xrealloc(term.dirty, newrow * sizeof(*term.dirty));
	for (i = 0; i < newrow; i++)
		term.dirty[i] = 1;

	term.tabs = xmalloc(newcol * sizeof(*term.tabs));
	memset(term.tabs, 0, newcol * sizeof(*term.tabs));
	if (oldtabs) {
		memcpy(term.tabs, oldtabs, MIN(oldcol, newcol) * sizeof(*term.tabs));
		free(oldtabs);
	}
	for (i = tabspaces; i < newcol; i += tabspaces)
		term.tabs[i] = 1;

	for (y = 0; y < oldrow; y++)
		graphics_recycle_line(oldline[y]);
	for (y = 0; y < oldrow; y++)
		free(oldline[y]);
	free(oldline);
	/* A line taken back out of the history (ESC M) can still have an image. */
	if (graphics_placement_count())
		for (i = 0; i < HISTSIZE; i++)
			if (oldhist[i])
				graphics_recycle_line(oldhist[i]);
	for (i = 0; i < HISTSIZE; i++)
		free(oldhist[i]);

	term.col = newcol;
	term.maxcol = newcol;
	term.row = newrow;
	term.scr = MIN(oldscr, term.histn);
	term.top = 0;
	term.bot = newrow - 1;
	term.c = c;
	if (cursor_abs >= 0) {
		term.c.y = (int)(cursor_abs - screen_start);
		term.c.x = cursor_x;
	}
	tmoveto(term.c.x, term.c.y);
	LIMIT(term.ocx, 0, newcol - 1);
	LIMIT(term.ocy, 0, newrow - 1);
	rffree(&rf);
	return 1;
}

void
tresize(int col, int row)
{
	int i, j;
	int tmp;
	int minrow, mincol;
	int *bp;
	TCursor c;

	if (tresize_reflow(col, row))
		return;

	tmp = col;
	if (!term.maxcol)
		term.maxcol = term.col;
	col = MAX(col, term.maxcol);
	minrow = MIN(row, term.row);
	mincol = MIN(col, term.maxcol);

	if (col < 1 || row < 1) {
		fprintf(stderr,
		        "tresize: error resizing to %dx%d\n", col, row);
		return;
	}

	/*
	 * slide screen to keep cursor where we expect it -
	 * tscrollup would work here, but we can optimize to
	 * memmove because we're freeing the earlier lines
	 */
	for (i = 0; i <= term.c.y - row; i++) {
		graphics_recycle_line(term.line[i]);
		graphics_recycle_line(term.alt[i]);
		free(term.line[i]);
		free(term.alt[i]);
	}
	/* ensure that both src and dst are not NULL */
	if (i > 0) {
		memmove(term.line, term.line + i, row * sizeof(Line));
		memmove(term.alt, term.alt + i, row * sizeof(Line));
	}
	for (i += row; i < term.row; i++) {
		graphics_recycle_line(term.line[i]);
		graphics_recycle_line(term.alt[i]);
		free(term.line[i]);
		free(term.alt[i]);
	}

	/* resize to new height */
	term.line = xrealloc(term.line, row * sizeof(Line));
	term.alt  = xrealloc(term.alt,  row * sizeof(Line));
	term.dirty = xrealloc(term.dirty, row * sizeof(*term.dirty));
	term.tabs = xrealloc(term.tabs, col * sizeof(*term.tabs));

	/* Keep unused history slots unallocated.  A slot receives a blank line on
	 * its first scroll in tscrollup()/tscrolldown(). */
	for (i = 0; i < HISTSIZE; i++) {
		uintptr_t oldline = (uintptr_t)term.hist[i];
		if (!term.hist[i])
			continue;
		term.hist[i] = xrealloc(term.hist[i], col * sizeof(Glyph));
		graphics_reanchor_line_address(oldline, term.hist[i]);
		for (j = mincol; j < col; j++) {
			term.hist[i][j] = term.c.attr;
			term.hist[i][j].u = ' ';
		}
	}

	/* resize each row to new width, zero-pad if needed */
	for (i = 0; i < minrow; i++) {
		uintptr_t oldline = (uintptr_t)term.line[i];
		uintptr_t oldalt = (uintptr_t)term.alt[i];
		term.line[i] = xrealloc(term.line[i], col * sizeof(Glyph));
		term.alt[i]  = xrealloc(term.alt[i],  col * sizeof(Glyph));
		graphics_reanchor_line_address(oldline, term.line[i]);
		graphics_reanchor_line_address(oldalt, term.alt[i]);
	}

	/* allocate any new rows */
	for (/* i = minrow */; i < row; i++) {
		term.line[i] = xmalloc(col * sizeof(Glyph));
		term.alt[i] = xmalloc(col * sizeof(Glyph));
	}
	if (col > term.maxcol) {
		bp = term.tabs + term.maxcol;

		memset(bp, 0, sizeof(*term.tabs) * (col - term.maxcol));
		while (--bp > term.tabs && !*bp)
			/* nothing */ ;
		for (bp += tabspaces; bp < term.tabs + col; bp += tabspaces)
			*bp = 1;
	}
	/* update terminal size */
	term.col = tmp;
	term.maxcol = col;
	term.row = row;
	/* reset scrolling region */
	tsetscroll(0, row-1);
	/* make use of the LIMIT in tmoveto */
	tmoveto(term.c.x, term.c.y);
	/* Clearing both screens (it makes dirty all lines) */
	c = term.c;
	for (i = 0; i < 2; i++) {
		if (mincol < col && 0 < minrow) {
			tclearregion(mincol, 0, col - 1, minrow - 1);
		}
		if (0 < col && minrow < row) {
			tclearregion(0, minrow, col - 1, row - 1);
		}
		tswapscreen();
		tcursor(CURSOR_LOAD);
	}
	term.c = c;
}

void
resettitle(void)
{
	xsettitle(NULL);
}

void
drawregion(int x1, int y1, int x2, int y2)
{
	int y;

	search_invalidate_cache();
	for (y = y1; y < y2; y++) {
		if (!term.dirty[y])
			continue;

		term.dirty[y] = 0;
		xdrawline(TLINE(y), x1, y, x2);
	}
}

void
draw(void)
{
	int cx = term.c.x, ocx = term.ocx, ocy = term.ocy;

	smoothscroll_frame();
	if (!xstartdraw())
		return;

	/* Debug mode: force full redraw so overlays clean up when prompt moves */
	if (debug_mode)
		tfulldirt();

	/* adjust cursor position */
	LIMIT(term.ocx, 0, term.col-1);
	LIMIT(term.ocy, 0, term.row-1);
	if (term.ocx > 0 && term.line[term.ocy][term.ocx].mode & ATTR_WDUMMY)
		term.ocx--;
	if (cx > 0 && term.line[term.c.y][cx].mode & ATTR_WDUMMY)
		cx--;

	drawregion(0, 0, term.col, term.row);
	smoothscroll_drawextra();

	if (tisvimnav()) {
		/* Draw vim navigation cursor */
		int vy = vimnav.y;
		int vx = vimnav.x;
		int voy = vimnav.oy;
		int vox = vimnav.ox;

		/* Clamp cursor to valid content (prompt is at term.scr + term.c.y).
		 * Handles Ctrl+L (clear screen) moving the prompt up.
		 * Skip in forced mode on alt screen - full screen is navigable. */
		if (!(vimnav.forced && IS_SET(MODE_ALTSCREEN))) {
			int max_valid_y = term.scr + term.c.y;
			if (vy > max_valid_y) {
				vy = max_valid_y;
				vimnav.y = vy;
				if (term.scr == 0) {
					vx = term.c.x;
					vimnav.x = vx;
					vimnav.savedx = vx;
					vimnav.last_shell_x = term.c.x;
				}
			}
		}

		/* Sync cursor with shell only when shell cursor actually moved.
		 * This allows h/l movement while still tracking zsh cursor changes.
		 * Note: Don't decrement here - zsh already handles vim cursor offset.
		 * Skip terminal-owned modes - no shell coordination. */
		if (!vimnav_terminal_owned() &&
		    term.scr == 0 && vy == term.c.y && term.c.x != vimnav.last_shell_x) {
			vx = term.c.x;
			vimnav.x = vx;
			vimnav.savedx = vx;
			vimnav.last_shell_x = term.c.x;  /* Update tracked position */
		}

		LIMIT(vx, 0, term.col - 1);
		LIMIT(vy, 0, term.row - 1);
		LIMIT(vox, 0, term.col - 1);
		LIMIT(voy, 0, term.row - 1);

		/* Forced nav and Ctrl+V use the same emphatic block cursor. */
		if (vimnav_terminal_owned()) {
			int saved = xgetcursor();
			xsetcursor(2);
			xdrawcursor(vx, vy, TLINE(vy)[vx],
					vox, voy, TLINE(voy)[vox]);
			xsetcursor(saved);
		} else {
			xdrawcursor(vx, vy, TLINE(vy)[vx],
					vox, voy, TLINE(voy)[vox]);
		}

		vimnav.ox = vimnav.x;
		vimnav.oy = vimnav.y;
	} else if (term.scr == 0) {
		/* Normal shell cursor */
		xdrawcursor(cx, term.c.y, term.line[term.c.y][cx],
				term.ocx, term.ocy, term.line[term.ocy][term.ocx]);
	}

	term.ocx = cx;
	term.ocy = term.c.y;
	xfinishdraw();
	if (ocx != term.ocx || ocy != term.ocy)
		xximspot(term.ocx, term.ocy);
}

void
redraw(void)
{
	tfulldirt();
	draw();
}
