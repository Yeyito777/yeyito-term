#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <MetalKit/MetalKit.h>
#import <QuartzCore/QuartzCore.h>

#ifdef MIN
#undef MIN
#endif
#ifdef MAX
#undef MAX
#endif

#include <arpa/inet.h>
#include <ctype.h>
#include <dispatch/dispatch.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <locale.h>
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <math.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

char *argv0;
#include "../arg.h"
#include "../st.h"
#include "../win.h"
#include "../graphics.h"
#include "../render/image_occlusion.h"
#include "../render/smoothscroll.h"
#include "../persist.h"
#include "../vimnav.h"
#include "../cmdline.h"
#include "../search.h"
#include "keysyms.h"
#include "glyph_layout.h"
#include "native.h"
#include "locale.h"
#include "pty.h"
#include "reveal.h"
#include "spare.h"
#include "videoplayer.h"
#include "launchlog.h"
#include "control.h"
#include "text_input.h"
#include "pasteboard5522.h"
#include "../sync.h"

static ImageOcclusion imageOcclusion;

enum MacCellLayer {
	MAC_CELL_BASE,
	MAC_CELL_OVERLAY,
	MAC_CELL_IMAGE_OCCLUSION,
};

typedef struct {
	uint mod;
	KeySym keysym;
	void (*func)(const Arg *);
	const Arg arg;
} Shortcut;

typedef struct {
	uint mod;
	uint button;
	void (*func)(const Arg *);
	const Arg arg;
	uint release;
} MouseShortcut;

typedef struct {
	KeySym k;
	uint mask;
	char *s;
	signed char appkey;
	signed char appcursor;
} Key;

static void clipcopy(const Arg *);
void clippaste(const Arg *);
static void numlock(const Arg *);
static void selpaste(const Arg *);
static void zoom(const Arg *);
static void zoomabs(const Arg *);
static void zoomreset(const Arg *);
static void ttysend(const Arg *);

#include "../config.h"
#include "../sshind.h"
#include "../notif.h"

#define IS_SET(flag) ((win.mode & (flag)) != 0)
#define NOTIF_META_SEP '\x1e'
#define NOTIF_META_DELIM '\x1f'

@class STAppDelegate;

@interface STMetalView : MTKView <MTKViewDelegate, NSTextInputClient>
@property(nonatomic, strong) NSMutableAttributedString *marked;
@property(nonatomic) NSRange markedSelection;
/* Draw a glide frame now, outside the display link (the glide watchdog). */
- (void)glideDraw;
/* The view's display link ticked (glide clock, macOS 14+). */
- (void)glideLinkFired:(id)link;
@end

TermWindow win;
char *usedfont;
double usedfontsize;

static NSWindow *nativeWindow;
static STMetalView *nativeView;
static STAppDelegate *appDelegate;
static MacColor *palette;
static size_t paletteCount;
static int ttyfd = -1;
static int drawingFrame;
static int redrawPending;
static double redrawDeadline;	/* when the pending redraw runs */
static dispatch_source_t redrawTimer;
static double lastFrameTime;	/* CACurrentMediaTime() of the last draw */
static double framePeriod(void);
static void redrawAfter(double delay);
static void ttyParseBeforeFrame(void);
static void keyRedraw(unsigned long writesBefore);
/* What asked for frames since the last one (the frame timing log). */
enum {
	FRAMELOG_VIDEO = 1 << 0,
	FRAMELOG_KEY = 1 << 1,
	FRAMELOG_WATCHDOG = 1 << 2,
};
static unsigned frameLogFlags;
static SyncUpdate syncUpdate;
static int shuttingDown;
static int cursorKind;
static int imeCol, imeRow;
static uint pressedButtons;
static char *primarySelection;
static NSData *primaryImage;
static STPasteboard5522 *pasteboard5522;
static double defaultFontSize;
static double fontWidthSpacing = 1.0;
static int windowRevealed;
static NSUInteger windowRevealGeneration;
static int managedWindowReveal;
static int managedWindowRevealRequested;
static const char macosDefaultFont[] = "SFMono-Regular:size=11";
static const double macosDefaultFontWidthSpacing = 1.004032258064516;
static dispatch_source_t ttySource;
/* PTY output handled so far (tests/macos_headless reports it). */
static struct {
	unsigned long long bytes, events;
	double seconds, longest;	/* longest: one parse batch, until reset */
} ttyStats;
static dispatch_source_t blinkSource;
static dispatch_source_t persistSource;
static dispatch_source_t notificationSource;
static dispatch_source_t termSource;
static dispatch_source_t interruptSource;
static dispatch_source_t hangupSource;
static dispatch_source_t quitSource;
static dispatch_source_t controlSource;
static dispatch_source_t revealSource;
static int controlFD = -1;
static char controlPath[sizeof(((struct sockaddr_un *)0)->sun_path)];
static id glideViewLink;		/* CADisplayLink; nil: none or MTKView's */
static int glideViewLinkOff = -1;	/* ST_GLIDE_VIEW_LINK=0 */
static int glideClockRunning;		/* link frames wanted (runGlideClock) */
static void setGlideLinkRate(void);
static int spareWaiting;
static dispatch_source_t spareCheckSource;
static id<NSObject> spareActivity;
static char spareRuntime[PATH_MAX];
static char spareSlot[PATH_MAX];
static double sparePublished;          /* wall clock */

/* Launch diagnostics of a claimed spare (launchlog.h), logged once
 * LAUNCH_STATS_SECONDS after the claim: CACurrentMediaTime() stamps, 0 until
 * reached. Only in-memory stamps and counters until then. */
#define LAUNCH_STATS_SECONDS 3
static struct {
	int active;
	double wallclock;                  /* when the spawn request arrived */
	double spareage;                   /* s, -1 if unknown */
	double received, handled, ordered, started, revealed, output, frame,
	    presented, content;
	unsigned int frames, slow;         /* drawn; of those, over 33 ms */
	double maxframe;                   /* ms */
	struct rusage usage;               /* at the claim */
	char command[64];
} launchStats;

static char *opt_class;
static char **opt_cmd;
static char *opt_embed;
static char *opt_font;
static char *opt_io;
static char *opt_line;
static char *opt_name;
static char *opt_title;
static char *opt_fromsave;
static int opt_fromorphan;
static int opt_spare;
static char *opt_spareslot;
static int opt_fixed;
static int opt_x, opt_y;
static int opt_has_position;

typedef struct {
	int active;
	char host[256];
	int width, height;
} NativeSSHIndicator;

typedef struct {
	int active;
	char msg[512];
	int lineOffset[NOTIF_MAX_LINES];
	int lineLength[NOTIF_MAX_LINES];
	int lineCount;
	int timeoutMs;
	double fontScale;
	MacColor fg, bg, border;
	struct timespec shown;
	int width, height;
} NativeToast;

static NativeSSHIndicator sshIndicator;
static struct {
	NativeToast toasts[NOTIF_MAX_TOASTS];
	int count;
} notifications;

static void nativeResize(double, double);
static void updateSmoothScrollClock(void);
static void updateDisplayRate(void);
static void nativeHandleKey(NSEvent *, int);
static void nativeFocus(int);
static void startControlSocket(void);
static void stopControlSocket(void);
static void cleanupNative(void);
static void buildMenu(void);
static void scheduleWindowReveal(void);
static void updateWindowReveal(void);
static void claimSpare(const char *, size_t, double);
static void launchStatsFrame(double, unsigned long);
static void launchStatsPresented(double);
static void logLaunchStats(int);

static double
parseFontSize(const char *description)
{
	const char *p;
	if (!description)
		return 14.0;
	p = strstr(description, "pixelsize=");
	if (p)
		return MAX(1.0, strtod(p + 10, NULL));
	p = strstr(description, "size=");
	if (p)
		return MAX(1.0, strtod(p + 5, NULL));
	return 14.0;
}

static int
parseHexComponent(const char *value, float *component)
{
	size_t length = strlen(value);
	if (!BETWEEN(length, 1, 4))
		return 0;
	for (size_t i = 0; i < length; i++)
		if (!isxdigit((unsigned char)value[i]))
			return 0;
	unsigned long maximum = (1UL << (4 * length)) - 1;
	*component = strtoul(value, NULL, 16) / (float)maximum;
	return 1;
}

MacColor
macos_parse_color(const char *value, MacColor fallback)
{
	unsigned int red, green, blue, alpha = 255;
	if (!value)
		return fallback;
	if (value[0] == '#') {
		if (strlen(value) == 7 &&
		    sscanf(value + 1, "%02x%02x%02x", &red, &green, &blue) == 3)
			return (MacColor){red / 255.0f, green / 255.0f,
			    blue / 255.0f, 1.0f};
		if (strlen(value) == 9 &&
		    sscanf(value + 1, "%02x%02x%02x%02x", &red, &green,
		    &blue, &alpha) == 4)
				return (MacColor){red / 255.0f, green / 255.0f,
				    blue / 255.0f, alpha / 255.0f};
	}
	if (!strncmp(value, "rgb:", 4) || !strncmp(value, "rgba:", 5)) {
		char rpart[5] = {0}, gpart[5] = {0}, bpart[5] = {0}, apart[5] = {0};
		char extra;
		float rvalue, gvalue, bvalue, avalue = 1.0f;
		int rgba = value[3] == 'a';
		int fields = rgba ?
		    sscanf(value, "rgba:%4[0-9A-Fa-f]/%4[0-9A-Fa-f]/%4[0-9A-Fa-f]/%4[0-9A-Fa-f]%c",
		        rpart, gpart, bpart, apart, &extra) :
		    sscanf(value, "rgb:%4[0-9A-Fa-f]/%4[0-9A-Fa-f]/%4[0-9A-Fa-f]%c",
		        rpart, gpart, bpart, &extra);
		if (fields == (rgba ? 4 : 3) &&
		    parseHexComponent(rpart, &rvalue) &&
		    parseHexComponent(gpart, &gvalue) &&
		    parseHexComponent(bpart, &bvalue) &&
		    (!rgba || parseHexComponent(apart, &avalue)))
			return (MacColor){rvalue, gvalue, bvalue, avalue};
	}
	NSDictionary<NSString *, NSColor *> *named = @{
		@"black": NSColor.blackColor,
		@"white": NSColor.whiteColor,
		@"red": NSColor.redColor,
		@"green": NSColor.greenColor,
		@"blue": NSColor.blueColor,
		@"yellow": NSColor.yellowColor,
		@"cyan": NSColor.cyanColor,
		@"magenta": NSColor.magentaColor,
	};
	NSColor *color = named[[NSString stringWithUTF8String:value].lowercaseString];
	color = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
	if (color)
		return (MacColor){color.redComponent, color.greenComponent,
		    color.blueComponent, color.alphaComponent};
	return fallback;
}

static MacColor
indexedColor(uint32_t color)
{
	if (IS_TRUECOL(color))
		return (MacColor){((color >> 16) & 0xff) / 255.0f,
		    ((color >> 8) & 0xff) / 255.0f,
		    (color & 0xff) / 255.0f, 1.0f};
	if (!paletteCount)
		return (MacColor){1, 1, 1, 1};
	return palette[MIN(color, paletteCount - 1)];
}

void
xloadcols(void)
{
	paletteCount = MAX(LEN(colorname), 256);
	palette = xrealloc(palette, paletteCount * sizeof(*palette));
	for (size_t i = 0; i < paletteCount; i++) {
		if (i < LEN(colorname) && colorname[i]) {
			palette[i] = macos_parse_color(colorname[i],
			    (MacColor){1, 1, 1, 1});
		} else if (BETWEEN(i, 16, 231)) {
			int n = (int)i - 16;
			int rr = n / 36, gg = (n / 6) % 6, bb = n % 6;
			int cv[6] = {0, 95, 135, 175, 215, 255};
			palette[i] = (MacColor){cv[rr] / 255.0f,
			    cv[gg] / 255.0f, cv[bb] / 255.0f, 1};
		} else if (BETWEEN(i, 232, 255)) {
			float gray = (8 + 10 * ((int)i - 232)) / 255.0f;
			palette[i] = (MacColor){gray, gray, gray, 1};
		} else {
			palette[i] = (MacColor){0, 0, 0, 1};
		}
	}
}

int
xsetcolorname(int index, const char *name)
{
	if (!BETWEEN(index, 0, (int)paletteCount - 1) || !name)
		return 1;
	MacColor invalid = {-1, -1, -1, -1};
	MacColor parsed = macos_parse_color(name, invalid);
	if (parsed.r < 0)
		return 1;
	palette[index] = parsed;
	tfulldirt();
	macos_request_redraw();
	return 0;
}

int
xgetcolor(int index, unsigned char *red, unsigned char *green,
		unsigned char *blue)
{
	if (!BETWEEN(index, 0, (int)paletteCount - 1))
		return 1;
	*red = (unsigned char)lrintf(palette[index].r * 255);
	*green = (unsigned char)lrintf(palette[index].g * 255);
	*blue = (unsigned char)lrintf(palette[index].b * 255);
	return 0;
}

static double
cellWidth(void)
{
	return MAX(1, win.cw);
}

static double
cellHeight(void)
{
	return MAX(1, win.ch);
}

static void
updateCellMetrics(void)
{
	win.cw = MAX(1, (int)ceil(mac_renderer_cell_width() * cwscale *
	    fontWidthSpacing));
	win.ch = MAX(1, (int)ceil(mac_renderer_cell_height() * chscale));
	if (nativeWindow)
		nativeWindow.contentResizeIncrements = NSMakeSize(win.cw, win.ch);
}

static double cellX(int x) { return borderpx + floor(x * cellWidth() + 0.5); }
static double cellY(int y) { return borderpx + floor(y * cellHeight() + 0.5); }
static double cellRight(int x, int wide) { return cellX(x + (wide ? 2 : 1)); }
static double rowBottom(int y) { return cellY(y + 1); }

void
xgetdimensions(int *width, int *height, int *cellwidth, int *cellheight)
{
	double scale = mac_renderer_scale();
	if (width) *width = (int)lrint(win.tw * scale);
	if (height) *height = (int)lrint(win.th * scale);
	if (cellwidth) *cellwidth = (int)lrint(win.cw * scale);
	if (cellheight) *cellheight = (int)lrint(win.ch * scale);
}

int xgraphicsavailable(void) { return 1; }

static double
rowBaseline(int y)
{
	double top = cellY(y), bottom = rowBottom(y);
	double lineHeight = mac_renderer_ascent() + mac_renderer_descent();
	double extra = MAX(0.0, bottom - top - lineHeight);
	return top + ceil(extra / 2.0) + mac_renderer_ascent();
}

int xdrawrowtop(int row) { return (int)cellY(MAX(0, row)); }
int xdrawrowbottom(int row) { return (int)rowBottom(MAX(0, row)); }

/* Smooth scrolling (reference/smooth-scroll.md): quads of grid cell (x, y)
 * are shifted by its sub-row offset, rounded to device pixels, and clipped
 * to its band, so partial rows appear at band edges and rows/columns outside
 * the moving band never move.  Window UI (command line, toasts, SSH badge,
 * IME text) never sets a cell. */
static double
beginCell(int x, int y)
{
	int top, end, left, right;
	double dy = ss_device_round(smoothscroll_shift(x, y) * cellHeight(),
	    mac_renderer_scale());

	if (smoothscroll_clip(x, y, &top, &end, &left, &right))
		/* Full-width bands are not clipped horizontally at all. */
		mac_renderer_set_row(dy, 1, left == 0 ? -1e6 : cellX(left),
		    cellY(top), right >= tcol() ? 1e6 : cellX(right),
		    cellY(end));
	else
		mac_renderer_set_row(dy, 0, 0, 0, 0, 0);
	return dy;
}

static void
endCell(void)
{
	mac_renderer_set_row(0, 0, 0, 0, 0, 0);
}

static void
resolveGlyph(Glyph glyph, int x, int y, MacColor *foreground,
		MacColor *background)
{
	uint32_t fg = glyph.fg, bg = glyph.bg;
	MacColor resolvedFg, resolvedBg, temporary;
	(void)x;
	if ((glyph.mode & ATTR_BOLD_FAINT) == ATTR_BOLD && BETWEEN(fg, 0, 7))
		fg += 8;
	resolvedFg = indexedColor(fg);
	resolvedBg = indexedColor(bg);
	if (IS_SET(MODE_REVERSE)) {
		if (fg == defaultfg)
			resolvedFg = indexedColor(defaultbg);
		else {
			resolvedFg.r = 1.0f - resolvedFg.r;
			resolvedFg.g = 1.0f - resolvedFg.g;
			resolvedFg.b = 1.0f - resolvedFg.b;
		}
		if (bg == defaultbg)
			resolvedBg = indexedColor(defaultfg);
		else {
			resolvedBg.r = 1.0f - resolvedBg.r;
			resolvedBg.g = 1.0f - resolvedBg.g;
			resolvedBg.b = 1.0f - resolvedBg.b;
		}
	}
	if (y == vimnav_curline_y() && glyph.bg == defaultbg)
		resolvedBg = indexedColor(vimnav_curline_bg);
	if (debug_mode && glyph.bg == defaultbg) {
		int start, end;
		vimnav_prompt_line_range(&start, &end);
		if (start >= 0 && BETWEEN(y, start, end))
			resolvedBg = indexedColor(debug_prompt_bg);
	}
	if (glyph.mode & ATTR_SELECTED)
		resolvedBg = indexedColor(selectionbg);
	if (glyph.mode & ATTR_MATCH) {
		resolvedFg = resolvedBg;
		resolvedBg = indexedColor(search_match_bg);
	}
	if ((glyph.mode & ATTR_BOLD_FAINT) == ATTR_FAINT) {
		resolvedFg.r *= 0.5f;
		resolvedFg.g *= 0.5f;
		resolvedFg.b *= 0.5f;
	}
	if (glyph.mode & ATTR_REVERSE) {
		temporary = resolvedFg;
		resolvedFg = resolvedBg;
		resolvedBg = temporary;
	}
	if ((glyph.mode & ATTR_BLINK) && IS_SET(MODE_BLINK))
		resolvedFg = resolvedBg;
	if (glyph.mode & ATTR_INVISIBLE)
		resolvedFg = resolvedBg;
	*foreground = resolvedFg;
	*background = resolvedBg;
}

static void
drawCell(Glyph glyph, int x, int y, enum MacCellLayer layer, int applyHighlights)
{
	MacColor fg, bg;
	/* A departing line copied by smooth scrolling is not on the grid. */
	int plain = smoothscroll_plain();
	if (glyph.mode == ATTR_WDUMMY)
		return;
	if (applyHighlights && !plain && selection_active() && selected(x, y))
		glyph.mode |= ATTR_SELECTED;
	if (applyHighlights && !plain && search_active() && search_matched(x, y))
		glyph.mode |= ATTR_MATCH;
	resolveGlyph(glyph, x, plain ? INT_MIN : y, &fg, &bg);
	beginCell(x, y);
	double left = cellX(x), top = cellY(y);
	double width = cellRight(x, glyph.mode & ATTR_WIDE) - left;
	double height = rowBottom(y) - top;
	enum MacRenderLayer bgLayer = layer == MAC_CELL_OVERLAY ?
	    MAC_LAYER_OVERLAY_BACKGROUND : layer == MAC_CELL_IMAGE_OCCLUSION ?
	    MAC_LAYER_IMAGE_BACKGROUND : MAC_LAYER_BACKGROUND;
	enum MacRenderLayer textLayer = layer == MAC_CELL_OVERLAY ?
	    MAC_LAYER_OVERLAY_TEXT : layer == MAC_CELL_IMAGE_OCCLUSION ?
	    MAC_LAYER_IMAGE_TEXT : MAC_LAYER_TEXT;
	enum MacRenderLayer decoLayer = layer == MAC_CELL_OVERLAY ?
	    MAC_LAYER_OVERLAY_DECORATION : layer == MAC_CELL_IMAGE_OCCLUSION ?
	    MAC_LAYER_IMAGE_DECORATION : MAC_LAYER_DECORATION;
	MacColor clear = indexedColor(IS_SET(MODE_REVERSE) ? defaultfg : defaultbg);
	/* Only base cells may omit the clear-color background. Above an image,
	 * even a blank/default-background cell must erase the pixels beneath it. */
	if (layer != MAC_CELL_BASE || bg.r != clear.r || bg.g != clear.g ||
	    bg.b != clear.b || bg.a != clear.a)
		mac_renderer_rect(bgLayer, left, top, width, height, bg);
	/* Concealed text paints nothing, so an image below text shows through. */
	if (glyph.mode & ATTR_INVISIBLE) {
		endCell();
		return;
	}
	if (glyph.u != ' ' && glyph.u != 0) {
		MacGlyphRect block;
		if (blockdraw && macos_filled_block_rect(glyph.u, left, top,
		    width, height, mac_renderer_scale(), &block)) {
			mac_renderer_rect(textLayer, block.x, block.y, block.width,
			    block.height, fg);
		} else {
			unsigned int style = 0;
			if (glyph.mode & ATTR_BOLD) style |= MAC_FONT_BOLD;
			if (glyph.mode & ATTR_ITALIC) style |= MAC_FONT_ITALIC;
			if (glyph.mode & ATTR_EMOJI) style |= MAC_FONT_EMOJI;
			mac_renderer_rune(textLayer, glyph.u, style, left, top,
			    rowBaseline(y), width, height, fg);
		}
	}
	if (glyph.mode & ATTR_UNDERLINE)
		mac_renderer_rect(decoLayer, left, rowBaseline(y) + 1,
		    cellRight(x, 0) - left, 1, fg);
	if (glyph.mode & ATTR_STRUCK)
		mac_renderer_rect(decoLayer, left, top + height / 2,
		    cellRight(x, 0) - left, 1, fg);
	endCell();
}

int
xstartdraw(void)
{
	/* Keep the last completed drawable visible until DEC mode 2026 ends. */
	if (IS_SET(MODE_SYNC))
		return 0;
	if (!drawingFrame) {
		macos_request_redraw();
		return 0;
	}
	MacColor clear = indexedColor(IS_SET(MODE_REVERSE) ? defaultfg : defaultbg);
	if (!mac_renderer_begin(clear))
		return 0;
	image_occlusion_begin(&imageOcclusion);
	/* CAMetalLayer rotates drawables; rebuild a complete correct frame. */
	tfulldirt();
	return 1;
}

static void xdrawlineseg(Line, int, int, int);

void
xdrawline(Line line, int x1, int y, int x2)
{
	int x, end;

	/* Smooth scrolling: draw the row as segments that share one shift and
	 * clip (side panels drawn in place, app-driven rectangles). */
	for (x = x1; x < x2; x = end) {
		end = smoothscroll_segment(y, x, x2);
		xdrawlineseg(line, x, y, end);
	}
}

static void
xdrawlineseg(Line line, int x1, int y, int x2)
{
	/* Most of a screen is blank cells that draw nothing: no glyph, the
	 * clear color behind them and no highlight that could change that. */
	int blanks = !selection_active() && !search_active() && !debug_mode &&
	    y != vimnav_curline_y();

	for (int x = x1; x < x2; x++) {
		Glyph glyph = line[x];
		if (blanks && (glyph.u == ' ' || glyph.u == 0) &&
		    glyph.bg == defaultbg && !(glyph.mode & (ATTR_UNDERLINE |
		    ATTR_STRUCK | ATTR_REVERSE | ATTR_WDUMMY)))
			continue;
		drawCell(glyph, x, y, MAC_CELL_BASE, 1);
	}

	if (debug_mode && !smoothscroll_plain()) {
		int start, end;
		vimnav_prompt_line_range(&start, &end);
		if (start >= 0 && BETWEEN(y, start, end)) {
			const char *label = "     prompt line";
			int length = (int)strlen(label);
			double x = cellX(MAX(0, tlinelen(y)));
			double width = mac_renderer_text_width(label, length, 1.0);
			if (x + width <= win.w - borderpx) {
				beginCell(x1, y);
				mac_renderer_rect(MAC_LAYER_DECORATION, x, cellY(y),
				    width, rowBottom(y) - cellY(y),
				    indexedColor(debug_prompt_bg));
				beginCell(x1, y);
				mac_renderer_text(MAC_LAYER_DECORATION, label, length, x,
				    rowBaseline(y), 1.0, indexedColor(debug_prompt_fg));
				endCell();
			}
		}
	}
}

void
xdrawcursor(int cx, int cy, Glyph glyph, int ox, int oy, Glyph oldGlyph)
{
	(void)ox; (void)oy; (void)oldGlyph;
	int terminalOwned = vimnav_terminal_owned();
	if ((IS_SET(MODE_HIDE) && !terminalOwned) || cmdline_active())
		return;
	double left = cellX(cx), top = cellY(cy);
	double width = cellRight(cx, 0) - left;
	double height = rowBottom(cy) - top;
	MacColor color;
	glyph.mode &= ATTR_BOLD | ATTR_ITALIC | ATTR_UNDERLINE |
	    ATTR_STRUCK | ATTR_WIDE | ATTR_EMOJI;
	if (terminalOwned) {
		glyph.fg = defaultbg;
		glyph.bg = TRUECOLOR(0xff, 0x6b, 0x6b);
		color = (MacColor){1.0f, 0.42f, 0.42f, 1};
	} else if (IS_SET(MODE_REVERSE)) {
		glyph.mode |= ATTR_REVERSE;
		glyph.bg = defaultfg;
		if (selected(cx, cy)) {
			glyph.fg = defaultrcs;
			color = indexedColor(defaultcs);
		} else {
			glyph.fg = defaultcs;
			color = indexedColor(defaultrcs);
		}
	} else {
		glyph.fg = defaultbg;
		glyph.bg = defaultcs;
		color = indexedColor(defaultcs);
	}

	beginCell(cx, cy);
	if (IS_SET(MODE_FOCUSED)) {
		switch (win.cursor) {
		case 7: glyph.u = 0x2603; /* fallthrough */
		case 0: case 1: case 2:
			drawCell(glyph, cx, cy, MAC_CELL_OVERLAY, 0);
			break;
		case 3: case 4:
			mac_renderer_rect(MAC_LAYER_OVERLAY_DECORATION, left,
			    top + height - cursorthickness, width,
			    cursorthickness, color);
			break;
		case 5: case 6:
			mac_renderer_rect(MAC_LAYER_OVERLAY_DECORATION, left, top,
			    cursorthickness, height, color);
			break;
		}
	} else {
		mac_renderer_rect(MAC_LAYER_OVERLAY_DECORATION, left, top, width, 1, color);
		mac_renderer_rect(MAC_LAYER_OVERLAY_DECORATION, left, top, 1, height, color);
		mac_renderer_rect(MAC_LAYER_OVERLAY_DECORATION, left + width - 1,
		    top, 1, height, color);
		mac_renderer_rect(MAC_LAYER_OVERLAY_DECORATION, left,
		    top + height - 1, width, 1, color);
	}
	endCell();
}

static void drawMarkedText(void);

static void
drawImageOcclusionCell(Glyph glyph, int x, int y, void *context)
{
	(void)context;
	drawCell(glyph, x, y, MAC_CELL_IMAGE_OCCLUSION, 1);
}

static void
drawGraphicsPlacement(const GraphicsPlacementView *placement, void *context)
{
	int stage = (int)(intptr_t)context;
	double scale = mac_renderer_scale();
	double x = cellX(placement->column) + placement->pixel_x / scale;
	double y = cellY(placement->row) + placement->pixel_y / scale;
	double width = placement->natural_size ? placement->source_width / scale :
	    cellX(placement->column + placement->columns) -
	    cellX(placement->column);
	double height = placement->natural_size ? placement->source_height / scale :
	    cellY(placement->row + placement->rows) - cellY(placement->row);

	/* Smooth scrolling: the image moves with its anchor row's band. */
	/* An image that left with a copied line shifts/clips like that line. */
	smoothscroll_image(placement->anchor);
	double dy = beginCell(placement->column, placement->row);
	smoothscroll_image(NULL);
	if (x >= borderpx + win.tw || x + width <= borderpx ||
	    y + dy >= borderpx + win.th || y + height + dy <= borderpx) {
		endCell();
		return;
	}
	/* A video draws its current frame; before its first, nothing. */
	if (placement->video &&
	    !mac_video_bind(placement->video, placement->serial)) {
		endCell();
		return;
	}
	/* An image below text that copies as text selects as one unit: its whole
	 * cell rectangle takes the selection background, under the image, after
	 * every cell background (the background layer is encoded before it). */
	if (placement->text && placement->z < 0 && placement->z >= INT32_MIN / 2 &&
	    selection_active() && selectedregion(placement->column,
	    placement->row, placement->columns, placement->rows)) {
		double cellLeft = cellX(placement->column), cellTop = cellY(placement->row);
		mac_renderer_rect(MAC_LAYER_BACKGROUND, cellLeft, cellTop,
		    cellX(placement->column + placement->columns) - cellLeft,
		    cellY(placement->row + placement->rows) - cellTop,
		    indexedColor(selectionbg));
	}
	mac_renderer_image(stage, placement->serial, placement->rgba,
	    placement->image_width, placement->image_height,
	    placement->source_x, placement->source_y,
	    placement->source_width, placement->source_height,
	    x, y, width, height);
	int selectedImage = placement->selected || (placement->z >= 0 &&
	    selection_active() &&
	    selectedregion(placement->column, placement->row,
	    placement->columns, placement->rows));
	/* Covering cells shift and clip by their own rows. */
	endCell();
	/* In an image clip region (OSC 2032 ; k) only the cells the image can
	 * draw over are remembered and composited. */
	ImageOcclusionClip region;
	int inregion = smoothscroll_image_clip(placement->column, placement->row,
	    &region.top, &region.end, &region.left, &region.right);
	image_occlusion_draw_clipped(&imageOcclusion, placement, tcol(), trow(),
	    tlineviewline, selectedImage ? NULL : drawImageOcclusionCell, NULL,
	    inregion ? &region : NULL);
	if (selectedImage) {
		MacColor color = indexedColor(selectionbg);
		color.a = 0.45f;
		smoothscroll_image(placement->anchor);
		beginCell(placement->column, placement->row);
		smoothscroll_image(NULL);
		mac_renderer_rect(stage == GRAPHICS_STAGE_ABOVE_TEXT ?
		    MAC_LAYER_IMAGE_DECORATION : MAC_LAYER_OVERLAY_DECORATION, x, y, width,
		    height, color);
		endCell();
	}
}

static void
freeGraphicsImage(uint64_t serial, void *context)
{
	(void)context;
	mac_renderer_remove_image(serial);
}

/* A video's shown frame changed: draw now (the display link already timed
 * it for the next refresh), not after the output-batching delay, unless a
 * frame was already drawn for this refresh. */
static void
videoRedraw(void)
{
	if (!nativeView || IS_SET(MODE_SYNC))
		return;
	frameLogFlags |= FRAMELOG_VIDEO;
	if (!redrawPending && CACurrentMediaTime() - lastFrameTime >= framePeriod())
		[nativeView setNeedsDisplay:YES];
	else
		macos_request_redraw();
}

void
xfinishdraw(void)
{
	if (graphics_placement_count()) {
		int first, end;
		tlineviewprepare();
		mac_renderer_set_image_clip(borderpx, borderpx, win.tw, win.th);
		smoothscroll_rows(&first, &end);
		for (int stage = 0; stage < 3; stage++)
			graphics_draw_rows(tisaltscreen(), stage, win.cw, win.ch,
			    first, end, tlineviewrow, drawGraphicsPlacement,
			    (void *)(intptr_t)stage);
	}
	image_occlusion_end(&imageOcclusion);
	sshind_draw();
	notif_draw();
	cmdline_draw();
	drawMarkedText();
	mac_renderer_end();
}

int xgpuactive(void) { return 1; }
int xgpuenabled(void) { return 1; }
void xsetgraphicsmode(int set) { (void)set; }

int
xgetcursor(void)
{
	return win.cursor;
}

int
xsetcursor(int cursor)
{
	if (!BETWEEN(cursor, 0, 7))
		return 1;
	win.cursor = cursor;
	return 0;
}

void
xsetmode(int set, unsigned int flags)
{
	int old = win.mode;
	MODBIT(win.mode, set, flags);
	if (!set && (flags & MODE_PASTEEVENT))
		[pasteboard5522 invalidate];
	if ((old ^ win.mode) & (MODE_REVERSE | MODE_MOUSE | MODE_HIDE)) {
		tfulldirt();
		macos_request_redraw();
	}
	if ((old ^ win.mode) & MODE_MOUSE)
		xsetmousecursor(IS_SET(MODE_MOUSE) ? 1 : 0);
	if ((old ^ win.mode) & MODE_SYNC) {
		struct timespec now;
		clock_gettime(CLOCK_MONOTONIC, &now);
		syncupdate_set(&syncUpdate, set, &now);
		if (set) {
			unsigned long generation = syncUpdate.generation;
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
			    (int64_t)synctimeout * NSEC_PER_MSEC),
			    dispatch_get_main_queue(), ^{
				if (syncUpdate.active &&
				    syncUpdate.generation == generation)
					xsetmode(0, MODE_SYNC);
			});
		} else {
			/* Present all mutations accumulated since BSU as one frame,
			 * without waiting for more: the update is complete. */
			tfulldirt();
			redrawAfter(0);
		}
	}
}

int
xismode(unsigned int flags)
{
	return (win.mode & flags) == flags;
}

void
xresetmode(void)
{
	xsetpointermotion(0);
	xsetmode(0, win.mode ^ winmoderestore(win.mode));
}

/* The view's tracking area always delivers mouseMoved:, and mouseReport()
 * filters motion by the 1002/1003 modes, so there is no event mask to flip. */
void xsetpointermotion(int set) { (void)set; }

static NSCursor *
nativeMouseCursor(void)
{
	return cursorKind == 1 ? NSCursor.arrowCursor :
	    cursorKind == 2 ? NSCursor.pointingHandCursor : NSCursor.IBeamCursor;
}

/* Whether the pointer is over the terminal in the key window, with no other
 * window covering it there: only then may st take over the cursor. */
static BOOL
nativePointerInView(void)
{
	if (!nativeWindow || !nativeView || !NSApp.isActive ||
	    !nativeWindow.isKeyWindow)
		return NO;
	NSPoint screen = NSEvent.mouseLocation;
	if ([NSWindow windowNumberAtPoint:screen belowWindowWithWindowNumber:0] !=
	    nativeWindow.windowNumber)
		return NO;
	NSPoint point = [nativeView convertPoint:
	    [nativeWindow convertPointFromScreen:screen] fromView:nil];
	return NSPointInRect(point, nativeView.visibleRect);
}

void
xsetmousecursor(int shape)
{
	cursorKind = shape;
	[nativeWindow invalidateCursorRectsForView:nativeView];
	/* Rebuilt cursor rects only take effect once the pointer moves again,
	 * but apps send OSC 777 mouseshape in reply to the motion that already
	 * happened.  Show the new shape now, as XDefineCursor does on X11. */
	if (nativePointerInView())
		[nativeMouseCursor() set];
}

void
xbell(void)
{
	if (!IS_SET(MODE_FOCUSED))
		[NSApp requestUserAttention:NSInformationalRequest];
	if (bellvolume)
		NSBeep();
}

void
xsettitle(char *title)
{
	DEFAULT(title, opt_title);
	if (title && *title)
		nativeWindow.title = [NSString stringWithUTF8String:title];
}

void
xcleanup(void)
{
	[pasteboard5522 invalidate];
	macos_pty_stop();
	stopControlSocket();
}

void
xseticontitle(char *title)
{
	DEFAULT(title, opt_title);
	if (title && *title)
		nativeWindow.miniwindowTitle = [NSString stringWithUTF8String:title];
}

void
xsetcwd(char *cwd)
{
	if (!cwd || !*cwd)
		return;
	NSString *path = [NSString stringWithUTF8String:cwd];
	nativeWindow.representedURL = [NSURL fileURLWithPath:path isDirectory:YES];
}

void xsetdwmsaveargv(const char *value) { (void)value; }

void
xximspot(int x, int y)
{
	imeCol = x;
	imeRow = y;
	[nativeView.inputContext invalidateCharacterCoordinates];
}

void
xsetsel(char *selection)
{
	if (!selection)
		return;
	free(primarySelection);
	primarySelection = selection;
	primaryImage = nil;
}

void
xsetimage(unsigned char *png, size_t length)
{
	primaryImage = nil;
	if (!png || !length) {
		free(png);
		return;
	}
	primaryImage = [NSData dataWithBytesNoCopy:png length:length
	    freeWhenDone:YES];
}

static void
writePaste(const char *text)
{
	if (!text)
		return;
	size_t length = strlen(text);
	char *copy = xmalloc(length + 1);
	memcpy(copy, text, length + 1);
	for (size_t i = 0; i < length; i++)
		if (copy[i] == '\n')
			copy[i] = '\r';
	if (tisvimnav_paste())
		while (length && copy[length - 1] == '\r')
			length--;
	if (IS_SET(MODE_BRCKTPASTE)) ttywrite("\033[200~", 6, 0);
	ttywrite(copy, length, 1);
	if (IS_SET(MODE_BRCKTPASTE)) ttywrite("\033[201~", 6, 0);
	free(copy);
	vimnav_paste_done();
}

static void
pasteboard5522Write(const char *data, size_t length, void *context)
{
	(void)context;
	ttywrite(data, length, 0);
}

static STPasteboard5522 *
nativePasteboard5522(void)
{
	if (!pasteboard5522)
		pasteboard5522 = [[STPasteboard5522 alloc]
		    initWithPasteboard:NSPasteboard.generalPasteboard
		    writer:pasteboard5522Write context:NULL];
	return pasteboard5522;
}

void
xclip5522read(const Clip5522Request *request)
{
	[nativePasteboard5522() readRequest:request];
}

static void
x5522paste(void)
{
	[nativePasteboard5522() beginPasteEvent];
}

static void
clipcopy(const Arg *unused)
{
	(void)unused;
	if (!primarySelection && !primaryImage)
		return;
	NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
	NSMutableArray<NSPasteboardType> *types = [NSMutableArray array];
	if (primarySelection)
		[types addObject:NSPasteboardTypeString];
	if (primaryImage)
		[types addObject:NSPasteboardTypePNG];
	[pasteboard declareTypes:types owner:nil];
	if (primarySelection)
		[pasteboard setString:[NSString stringWithUTF8String:primarySelection]
		    forType:NSPasteboardTypeString];
	if (primaryImage)
		[pasteboard setData:primaryImage forType:NSPasteboardTypePNG];
}

void xclipcopy(void) { clipcopy(NULL); }

void
clippaste(const Arg *unused)
{
	(void)unused;
	if (IS_SET(MODE_PASTEEVENT)) {
		x5522paste();
		return;
	}
	NSString *value = [NSPasteboard.generalPasteboard
	    stringForType:NSPasteboardTypeString];
	writePaste(value.UTF8String);
}

static void
selpaste(const Arg *unused)
{
	(void)unused;
	writePaste(primarySelection);
}

static void numlock(const Arg *unused) { (void)unused; win.mode ^= MODE_NUMLOCK; }
static void ttysend(const Arg *arg) { ttywrite(arg->s, strlen(arg->s), 1); }

static void
zoomabs(const Arg *arg)
{
	usedfontsize = MAX(1.0, arg->f);
	mac_renderer_set_font(usedfont, usedfontsize);
	updateCellMetrics();
	nativeResize(nativeView.bounds.size.width, nativeView.bounds.size.height);
	tfulldirt();
	macos_request_redraw();
}

static void zoom(const Arg *arg) { zoomabs(&(Arg){.f = usedfontsize + arg->f}); }
static void zoomreset(const Arg *unused) { (void)unused; zoomabs(&(Arg){.f = defaultFontSize}); }

static int
match(uint mask, uint state)
{
	return mask == XK_ANY_MOD || mask == (state & ~ignoremod);
}

static char *
kmap(KeySym symbol, uint state)
{
	int i;
	for (i = 0; i < (int)LEN(mappedkeys); i++)
		if (mappedkeys[i] == symbol)
			break;
	if (i == (int)LEN(mappedkeys) && (symbol & 0xffff) < 0xfd00)
		return NULL;
	for (Key *entry = key; entry < key + LEN(key); entry++) {
		if (entry->k != symbol || !match(entry->mask, state))
			continue;
		if (IS_SET(MODE_APPKEYPAD) ? entry->appkey < 0 : entry->appkey > 0)
			continue;
		if (IS_SET(MODE_NUMLOCK) && entry->appkey == 2)
			continue;
		if (IS_SET(MODE_APPCURSOR) ? entry->appcursor < 0 : entry->appcursor > 0)
			continue;
		return entry->s;
	}
	return NULL;
}

static int
kittyModifier(uint state)
{
	int modifier = 1;
	if (state & ShiftMask) modifier += 1;
	if (state & Mod1Mask) modifier += 2;
	if (state & ControlMask) modifier += 4;
	if (state & Mod4Mask) modifier += 8;
	return modifier;
}

static long
decodeUTF8(const char *buffer, int length)
{
	const unsigned char *s = (const unsigned char *)buffer;
	if (length <= 0) return 0;
	if (s[0] < 0x80) return s[0];
	if (length >= 2 && (s[0] & 0xe0) == 0xc0)
		return ((s[0] & 0x1f) << 6) | (s[1] & 0x3f);
	if (length >= 3 && (s[0] & 0xf0) == 0xe0)
		return ((s[0] & 0x0f) << 12) | ((s[1] & 0x3f) << 6) |
		    (s[2] & 0x3f);
	if (length >= 4 && (s[0] & 0xf8) == 0xf0)
		return ((s[0] & 7) << 18) | ((s[1] & 0x3f) << 12) |
		    ((s[2] & 0x3f) << 6) | (s[3] & 0x3f);
	return 0;
}

static long
kittyKeycode(KeySym symbol, uint state, const char *buffer, int length)
{
	if ((state & ControlMask) && BETWEEN(symbol, 'A', 'Z'))
		return 'a' + symbol - 'A';
	if ((state & ControlMask) && BETWEEN(symbol, 'a', 'z'))
		return symbol;
	long decoded = decodeUTF8(buffer, length);
	if (decoded) return decoded;
	switch (symbol) {
	case XK_Return: return 13;
	case XK_Tab: return 9;
	case XK_BackSpace: return 127;
	case XK_Escape: return 27;
	case XK_space: return 32;
	default:
		if (BETWEEN(symbol, 0x20, 0xff)) return symbol;
		return 0;
	}
}

static int
kittyWrite(KeySym symbol, uint state, const char *buffer, int length,
		int event)
{
	long code = kittyKeycode(symbol, state, buffer, length);
	char sequence[128];
	if (!code) return 0;
	int size = snprintf(sequence, sizeof(sequence), "\033[%ld;%d:%du",
	    code, kittyModifier(state), event);
	if (size <= 0 || size >= (int)sizeof(sequence)) return 0;
	ttywrite(sequence, size, 1);
	return 1;
}

static uint
nativeModifiers(NSEvent *event)
{
	NSEventModifierFlags flags = event.modifierFlags &
	    NSEventModifierFlagDeviceIndependentFlagsMask;
	uint state = 0;
	if (flags & NSEventModifierFlagShift) state |= ShiftMask;
	if (flags & NSEventModifierFlagControl) state |= ControlMask;
	if (flags & NSEventModifierFlagOption) state |= Mod1Mask;
	if (flags & NSEventModifierFlagCommand) state |= Mod4Mask;
	if (flags & NSEventModifierFlagCapsLock) state |= LockMask;
	if (flags & NSEventModifierFlagNumericPad) state |= Mod2Mask;
	return state;
}

static KeySym
nativeKeysym(NSEvent *event)
{
	switch (event.keyCode) {
	case 36: return XK_Return;
	case 48: return (event.modifierFlags & NSEventModifierFlagShift) ?
	    XK_ISO_Left_Tab : XK_Tab;
	case 51: return XK_BackSpace;
	case 53: return XK_Escape;
	case 114: return XK_Insert;
	case 115: return XK_Home;
	case 116: return XK_Prior;
	case 117: return XK_Delete;
	case 119: return XK_End;
	case 121: return XK_Next;
	case 123: return XK_Left;
	case 124: return XK_Right;
	case 125: return XK_Down;
	case 126: return XK_Up;
	case 122: return XK_F1; case 120: return XK_F2;
	case 99: return XK_F3; case 118: return XK_F4;
	case 96: return XK_F5; case 97: return XK_F6;
	case 98: return XK_F7; case 100: return XK_F8;
	case 101: return XK_F9; case 109: return XK_F10;
	case 103: return XK_F11; case 111: return XK_F12;
	case 105: return XK_F13; case 107: return XK_F14;
	case 113: return XK_F15; case 106: return XK_F16;
	case 64: return XK_F17; case 79: return XK_F18;
	case 80: return XK_F19; case 90: return XK_F20;
	case 76: return XK_KP_Enter;
	case 82: return XK_KP_0; case 83: return XK_KP_1;
	case 84: return XK_KP_2; case 85: return XK_KP_3;
	case 86: return XK_KP_4; case 87: return XK_KP_5;
	case 88: return XK_KP_6; case 89: return XK_KP_7;
	case 91: return XK_KP_8; case 92: return XK_KP_9;
	case 65: return XK_KP_Decimal; case 67: return XK_KP_Multiply;
	case 69: return XK_KP_Add; case 75: return XK_KP_Divide;
	case 78: return XK_KP_Subtract;
	default: break;
	}
	NSString *characters = event.charactersIgnoringModifiers;
	if (!characters.length)
		return NoSymbol;
	unichar character = [characters characterAtIndex:0];
	if (character >= 0xf700)
		return NoSymbol;
	if ((event.modifierFlags & NSEventModifierFlagShift) &&
	    BETWEEN(character, 'a', 'z'))
		character -= 'a' - 'A';
	return character;
}

static int
handleKeyEvent(KeySym symbol, uint state, const char *buffer, int length,
		int eventType, int repeat)
{
	if (IS_SET(MODE_KBDLOCK)) return 1;
	if (eventType == 3)
		return IS_SET(MODE_KITTYKBD) ?
		    kittyWrite(symbol, state, buffer, length, 3) : 1;
	if (cmdline_active()) {
		cmdline_handle_key(symbol, state, buffer, length);
		return 1;
	}
	if (symbol == XK_Shift_R && rightshiftseq && *rightshiftseq &&
	    !(state & ~(ShiftMask | LockMask | Mod2Mask))) {
		ttywrite(rightshiftseq, strlen(rightshiftseq), 1);
		return 1;
	}
	if (symbol == XK_Escape && (state & ShiftMask)) {
		if (vimnav.forced) vimnav_exit();
		else if (!tisvimnav()) vimnav_force_enter();
		else { vimnav.forced = 1; tfulldirt(); }
		macos_request_redraw();
		return 1;
	}
	if (tisvimnav() && vimnav_handle_key(symbol, state)) {
		macos_request_redraw();
		return 1;
	}
	if (!tisaltscreen() && (state & ControlMask)) {
		const char *insert = NULL;
		switch (symbol) {
		case XK_1: insert = "\xe2\x86\x90"; break;
		case XK_2: insert = "\xe2\x80\xa2"; break;
		case XK_3: insert = "\xe2\x86\x92"; break;
		case XK_4: insert = "<F17>"; break;
		case XK_5: insert = "<F18>"; break;
		case XK_6: insert = "<F19>"; break;
		case XK_7: insert = "<F20>"; break;
		case XK_8: insert = "<F21>"; break;
		case XK_9: insert = "\xe2\x80\xa6"; break;
		case XK_0: insert = "\xe2\x80\x93"; break;
		case XK_minus: insert = "\xe2\x80\x94"; break;
		}
		if (insert) { ttywrite(insert, strlen(insert), 1); return 1; }
	}
	/* A TUI that enabled DEC 5522 owns bare Ctrl+V as a rich paste event. */
	if (IS_SET(MODE_PASTEEVENT) && (symbol == 'v' || symbol == 'V') &&
	    (state & (ControlMask | ShiftMask)) == ControlMask &&
	    !(state & ~(ControlMask | LockMask | Mod2Mask))) {
		x5522paste();
		return 1;
	}
	if ((state & Mod4Mask) && (symbol == 'c' || symbol == 'C')) {
		clipcopy(NULL); return 1;
	}
	if ((state & Mod4Mask) && (symbol == 'v' || symbol == 'V')) {
		clippaste(NULL); return 1;
	}
	for (Shortcut *shortcut = shortcuts;
	    shortcut < shortcuts + LEN(shortcuts); shortcut++) {
		if (symbol == shortcut->keysym && match(shortcut->mod, state)) {
			shortcut->func(&shortcut->arg);
			return 1;
		}
	}
	char *mapped = kmap(symbol, state);
	if (mapped) {
		ttywrite(mapped, strlen(mapped), 1);
		return 1;
	}
	if (IS_SET(MODE_KITTYKBD) && kittyWrite(symbol, state, buffer,
	    length, repeat ? 2 : 1))
		return 1;
	/* Without the Kitty protocol, Cocoa gives us a literal '/' for Ctrl+/.
	 * Send the conventional Ctrl+_ byte so TUIs can distinguish it from
	 * search. Keep Kitty's disambiguated encoding when it is enabled. */
	if (macos_is_legacy_ctrl_slash(symbol, state & ShiftMask,
	    state & Mod1Mask, state & ControlMask, state & Mod4Mask)) {
		ttywrite("\037", 1, 1);
		return 1;
	}
	/* AppKit routes Escape and Tab through doCommandBySelector: instead of
	 * insertText:. Emit the bytes XLookupString supplies on the X11 backend,
	 * while leaving ordinary and composed text on the NSTextInput path. */
	if (symbol == XK_Escape) {
		ttywrite("\033", 1, 1);
		return 1;
	}
	if (symbol == XK_Tab) {
		ttywrite("\t", 1, 1);
		return 1;
	}
	if (!tisaltscreen() && (state & ControlMask)) {
		if (symbol == 'e' || symbol == 'E') { kscrolldown(&(Arg){.i=1}); return 1; }
		if (symbol == 'y' || symbol == 'Y') { kscrollup(&(Arg){.i=1}); return 1; }
		if (symbol == 'u' || symbol == 'U') { kscrollup(&(Arg){.i=26}); return 1; }
		if (symbol == 'd' || symbol == 'D') { kscrolldown(&(Arg){.i=26}); return 1; }
		if (symbol == 'b' || symbol == 'B') { kscrollup(&(Arg){.i=52}); return 1; }
		if (symbol == 'f' || symbol == 'F') { kscrolldown(&(Arg){.i=52}); return 1; }
	}
	if (!length)
		return 0;
	if (state & Mod4Mask)
		return 0;
	if (state & (ControlMask | Mod1Mask)) {
		if ((state & Mod1Mask) && !IS_SET(MODE_8BIT))
			ttywrite("\033", 1, 1);
		ttywrite(buffer, length, 1);
		return 1;
	}
	return 0;
}

/* The cell under a point in the view's coordinates. */
static int
viewColumn(NSPoint point)
{
	int column = (int)((point.x - borderpx) / cellWidth());
	int columns = win.cw ? MAX(1, win.tw / win.cw) : 1;
	LIMIT(column, 0, columns - 1);
	return column;
}

static int
viewRow(NSPoint point)
{
	double shift = ss_device_round(smoothscroll_view_shift() * cellHeight(),
	    mac_renderer_scale());
	int row = (int)floor((point.y - borderpx - shift) / cellHeight());
	LIMIT(row, 0, MAX(0, trow() - 1));
	return row;
}

static int
eventColumn(NSEvent *event)
{
	return viewColumn([nativeView convertPoint:event.locationInWindow fromView:nil]);
}

static int
eventRow(NSEvent *event)
{
	return viewRow([nativeView convertPoint:event.locationInWindow fromView:nil]);
}

static uint
buttonMask(uint button)
{
	return button == Button1 ? Button1Mask :
	    button == Button2 ? Button2Mask :
	    button == Button3 ? Button3Mask :
	    button == Button4 ? Button4Mask :
	    button == Button5 ? Button5Mask : 0;
}

/* Mouse input goes to an app that asked for it, unless forcemousemod is held
 * to select or scroll natively. */
static int
appGetsMouse(uint state)
{
	return IS_SET(MODE_MOUSE) && !(state & forcemousemod);
}

static int
mouseAction(uint button, uint state, int release)
{
	state &= ~buttonMask(button);
	for (MouseShortcut *shortcut = mshortcuts;
	    shortcut < mshortcuts + LEN(mshortcuts); shortcut++) {
		if (shortcut->release == (uint)release && shortcut->button == button &&
		    (match(shortcut->mod, state) ||
		    match(shortcut->mod, state & ~forcemousemod))) {
			shortcut->func(&shortcut->arg);
			return 1;
		}
	}
	return 0;
}

static int
selectionType(uint state)
{
	state &= ~(Button1Mask | forcemousemod);
	for (int type = 1; type < (int)LEN(selmasks); type++)
		if (match(selmasks[type], state))
			return type;
	return SEL_REGULAR;
}

/* Where mouse and modifier reports go; tests capture them. */
static void (*mouseReportWrite)(const char *, size_t, int) = ttywrite;

static void
mouseReport(int type, uint button, uint state, int x, int y)
{
	static int oldX, oldY;
	int code = 0, selectedButton = button;
	char buffer[40];
	if (type == 2) {
		if (x == oldX && y == oldY) return;
		if (!IS_SET(MODE_MOUSEMOTION) && !IS_SET(MODE_MOUSEMANY)) return;
		if (IS_SET(MODE_MOUSEMOTION) && pressedButtons == 0) return;
		for (selectedButton = 1; selectedButton <= 11 &&
		    !(pressedButtons & (1U << (selectedButton - 1))); selectedButton++);
		code = 32;
	} else {
		if (button < 1 || button > 11) return;
		if (type == 1 && IS_SET(MODE_MOUSEX10)) return;
		if (type == 1 && (button == 4 || button == 5)) return;
	}
	oldX = x; oldY = y;
	if ((!IS_SET(MODE_MOUSESGR) && type == 1) || selectedButton == 12)
		code += 3;
	else if (selectedButton >= 8) code += 128 + selectedButton - 8;
	else if (selectedButton >= 4) code += 64 + selectedButton - 4;
	else code += selectedButton - 1;
	if (!IS_SET(MODE_MOUSEX10))
		code += (state & ShiftMask ? 4 : 0) +
		    (state & Mod1Mask ? 8 : 0) +
		    (state & ControlMask ? 16 : 0);
	int length;
	if (IS_SET(MODE_MOUSESGR))
		length = snprintf(buffer, sizeof(buffer), "\033[<%d;%d;%d%c",
		    code, x + 1, y + 1, type == 1 ? 'm' : 'M');
	else if (x < 223 && y < 223)
		length = snprintf(buffer, sizeof(buffer), "\033[M%c%c%c",
		    32 + code, 32 + x + 1, 32 + y + 1);
	else return;
	mouseReportWrite(buffer, length, 0);
}

/* Shift, Option and Control as mode 7778 reports them: 1, 2 and 4. */
static uint
reportedModifiers(uint state)
{
	return (state & ShiftMask ? 1 : 0) | (state & Mod1Mask ? 2 : 0) |
	    (state & ControlMask ? 4 : 0);
}

/* A modifier pressed or let go (docs/modifier-report.md): with mode 7778 on
 * and the pointer over the view, tell the app the new Shift/Option/Control
 * state and the pointer's cell. Nothing for other modifiers (Caps Lock,
 * Command), and never a mouse report: the pointer did not move. */
static void
modifierChange(uint state, int inView, int x, int y)
{
	static uint previous;
	uint mods = reportedModifiers(state);
	char buffer[48];
	if (mods == previous) return;
	previous = mods;
	if (!IS_SET(MODE_MODREPORT) || !inView) return;
	int length = snprintf(buffer, sizeof(buffer), "\033[?7778;%u;%d;%d~",
	    mods, x + 1, y + 1);
	mouseReportWrite(buffer, length, 0);
}

/* Trackpads (and other precise devices) scroll the scrollback by pixels and
 * keep the system's momentum; the view snaps to a row once the gesture and
 * its momentum end.  Returns NO to keep the line-based path: smooth
 * scrolling off, the alternate screen, or Shift (Page Up/Down shortcuts). */
static BOOL
nativePreciseScroll(NSEvent *event, uint state)
{
	NSEventPhase phase = event.phase, momentum = event.momentumPhase;
	int held;

	if (!event.hasPreciseScrollingDeltas || (state & ShiftMask))
		return NO;
	held = (phase & (NSEventPhaseBegan | NSEventPhaseChanged |
	    NSEventPhaseStationary | NSEventPhaseMayBegin)) != 0;
	if (!smoothscroll_pixels(event.scrollingDeltaY, cellHeight(), held))
		return NO;
	if ((phase & (NSEventPhaseEnded | NSEventPhaseCancelled)) ||
	    (momentum & (NSEventPhaseEnded | NSEventPhaseCancelled)))
		smoothscroll_release();
	updateSmoothScrollClock();
	return YES;
}

/* Glides draw a frame per refresh of the screen the window is on: ProMotion
 * panels up to 120 Hz, external displays at theirs.  Moving the window to
 * another screen updates it (windowDidChangeScreen:). */
static void
updateDisplayRate(void)
{
	NSInteger fps = 60;
	NSScreen *screen = nativeWindow.screen ?: NSScreen.mainScreen;

	if (!nativeView)
		return;
	if (@available(macOS 12.0, *))
		fps = screen.maximumFramesPerSecond;
	if (fps <= 0)
		fps = 60;
	nativeView.preferredFramesPerSecond = fps;
	setGlideLinkRate();
}

/* Glide clock.  Glide frames come from a display link while a glide or a
 * pending snap needs them; at rest the view draws on demand, so an idle
 * terminal does no work.  On macOS 14+ that is the view's own CADisplayLink
 * asking for the display's full rate.  MTKView's link (a CVDisplayLink)
 * cannot ask for a rate: on a ProMotion panel it ticks at whatever rate the
 * panel idles at.  Measured on the owner's MacBook (Nov 2026), 100 ms of
 * frames after 400 ms idle, one per tick: MTKView's link 58-112 ms to its
 * first tick and then 90-106 ms apart; the view's link at 120 Hz 2-8 ms and
 * 8.3 ms apart.  ST_GLIDE_VIEW_LINK=0 uses MTKView's link. */
static void
setGlideLinkRate(void)
{
	if (@available(macOS 14.0, *)) {
		float fps = (float)nativeView.preferredFramesPerSecond;
		if (glideViewLink)
			((CADisplayLink *)glideViewLink).preferredFrameRateRange =
			    CAFrameRateRangeMake(fps, fps, fps);
	}
}

static BOOL
glideUsesViewLink(void)
{
	if (glideViewLinkOff < 0) {
		const char *on = getenv("ST_GLIDE_VIEW_LINK");
		glideViewLinkOff = on && !strcmp(on, "0");
	}
	if (glideViewLinkOff)
		return NO;
	if (@available(macOS 14.0, *))
		return YES;
	return NO;
}

static void
runGlideClock(BOOL run)
{
	if (!nativeView || glideClockRunning == run)
		return;
	glideClockRunning = run;
	nativeView.enableSetNeedsDisplay = !run;
	if (!glideUsesViewLink()) {
		nativeView.paused = !run;
		return;
	}
	if (@available(macOS 14.0, *)) {
		/* No window, no link (the headless harness ticks it itself). */
		if (run && !glideViewLink && nativeWindow) {
			CADisplayLink *link = [nativeView
			    displayLinkWithTarget:nativeView
			    selector:@selector(glideLinkFired:)];
			[link addToRunLoop:NSRunLoop.mainRunLoop
			    forMode:NSRunLoopCommonModes];
			glideViewLink = link;
			setGlideLinkRate();
		}
		((CADisplayLink *)glideViewLink).paused = !run;
	}
}

/* A link that stays slow is replaced: a new view link, or MTKView's paused
 * and resumed. */
static void
restartGlideClock(void)
{
	if (!nativeView || !glideClockRunning)
		return;
	if (glideViewLink) {
		[glideViewLink invalidate];
		glideViewLink = nil;
	}
	runGlideClock(NO);
	runGlideClock(YES);
}

/* Glide watchdog.  Glide frames come from a display link, and macOS
 * has been seen to slow one window's link to ~10 Hz for good while that
 * window's ordinary redraws stayed fast (Oct 2026: a glide frame every
 * 100 ms in one window, 8.3 ms in every other; a fresh window was fine).
 * While a glide runs, a timer checks twice per frame period and draws any
 * frame the link is late with: at the display's rate until the link's first
 * tick, then whenever it is 1.5 periods late.  Two cases are told apart:
 *
 * - A late first tick: the link can take a few frames to wake up when a
 *   glide starts (73-95 ms on the owner's ProMotion panel after an idle
 *   moment, Nov 2026).  The timer covers them, so a glide from idle starts
 *   within a frame; they are only counted.
 * - A slow link: 3 link intervals in a row (within glides, across them)
 *   of 2.5 periods or more.  Glides become timer-paced (the timer draws
 *   every frame while the link is behind), the link is restarted, and
 *   event=displaylink_slow is logged.  The link keeps running and is timed
 *   on its own: after 8 on-time ticks in a row the window goes back to it
 *   and logs event=displaylink_recovered (how long, how slow, and how many
 *   slow ticks came after the restart).  At most 20 episodes are logged per process.
 *
 * For tests, in a real window or the headless harness:
 * ST_DISPLAYLINK_THROTTLE_MS=N[:S] lets the link draw at most every N ms
 * (for the first S seconds only, if given); ST_DISPLAYLINK_START_MS=N holds
 * each glide's first tick back N ms; ST_GLIDE_WATCHDOG=0 turns the watchdog
 * off.  Without a window the event lines go to stdout. */
#define GLIDE_SLOW_RUN 3
#define GLIDE_SLOW_PERIODS 2.5
#define GLIDE_ONTIME_RUN 8
#define GLIDE_EPISODES_LOGGED 20
static dispatch_source_t glideWatchdog;
static int glideActive;			/* a glide is running */
static int glideLinkDrawing;		/* the view link is drawing this frame */
static int glideWatchdogDrawing;	/* the timer is drawing this frame */
static int glideTimerPaced;		/* the link was found slow */
static unsigned glideLinkOnTime;	/* on-time link ticks in a row */
static unsigned glideLinkSlowRun;	/* slow link intervals in a row */
static double glideSlowMs[GLIDE_SLOW_RUN];	/* the ones that began an episode */
static double glideLinkLast;		/* this glide's last link tick, 0: none */
static double glideStart;		/* when this glide began */
static double glideFirstTickMs = -1;	/* its first link tick, ms after that */
static unsigned long glideCount, glideLateStarts;	/* first tick late */
static unsigned long glideWatchdogFrames;	/* drawn by the timer */
static double glideWatchdogLast;	/* when the timer last drew */
static struct {
	unsigned count;			/* episodes in this process */
	double since;			/* CACurrentMediaTime() it began */
	unsigned slowTicks;		/* slow link intervals during it */
	double maxMs;			/* the longest of them */
	unsigned long timerFrames;	/* glideWatchdogFrames when it began */
} glideEpisode;
static double displayLinkThrottle = -1;	/* s; 0 off */
static double displayLinkThrottleUntil;	/* CACurrentMediaTime(); 0 always */
static double displayLinkStartDelay;	/* s */
static int glideWatchdogOff = -1;
static void logDisplayLinkSlow(double firstTickMs);
static void logDisplayLinkRecovered(double now, int exiting);

/* Always on: each glide's frames, so a slow one is in launch.log as
 * event=glide_slow (p50 over 1.5 periods between its frames, or p90 over 4)
 * without a frame log running.  At most one line per 2 s, 200 per process. */
#define GLIDE_SAMPLES 512
static struct {
	double lastFrame;		/* this glide's last drawn frame */
	unsigned frames, linkFrames, timerFrames;
	unsigned samples, linkSamples;	/* intervals kept below */
	float interval[GLIDE_SAMPLES];	/* ms between its drawn frames */
	float link[GLIDE_SAMPLES];	/* ms between its link ticks */
	double maxWait;			/* longest wait for a drawable, s */
	double lastLogged;		/* CACurrentMediaTime() of the last line */
	unsigned logged, suppressed;
} glideStats;
static void endGlideStats(double now);

static void
stopGlideWatchdog(void)
{
	if (!glideWatchdog)
		return;
	dispatch_source_cancel(glideWatchdog);
	glideWatchdog = nil;
}

static void
glideWatchdogTick(void)
{
	double now = CACurrentMediaTime(), period = framePeriod();

	if (!nativeView || !smoothscroll_pending()) {
		stopGlideWatchdog();
		return;
	}
	if (now - lastFrameTime < period * 0.9)
		return;
	/* A link that has recovered draws its own frames, not two per refresh;
	 * one that is on time needs no help. */
	if (glideTimerPaced ? glideLinkOnTime && now - glideLinkLast < period * 1.5
	    : glideLinkLast && now - glideLinkLast < period * 1.5)
		return;
	glideWatchdogDrawing = 1;
	glideWatchdogFrames++;
	glideWatchdogLast = now;
	frameLogFlags |= FRAMELOG_WATCHDOG;
	[nativeView glideDraw];
	glideWatchdogDrawing = 0;
}

static void
startGlideWatchdog(void)
{
	uint64_t interval;

	if (glideWatchdogOff < 0) {
		const char *on = getenv("ST_GLIDE_WATCHDOG");
		glideWatchdogOff = on && !strcmp(on, "0");
	}
	if (glideWatchdog || glideWatchdogOff)
		return;
	/* Strict: macOS otherwise coalesces this timer, and after an idle
	 * moment its first check came 20-200 ms late.  The first check runs at
	 * once: a glide that began outside a frame (the wheel) draws now. */
	interval = (uint64_t)(framePeriod() / 2 * NSEC_PER_SEC);
	glideWatchdog = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0,
	    DISPATCH_TIMER_STRICT, dispatch_get_main_queue());
	dispatch_source_set_timer(glideWatchdog, DISPATCH_TIME_NOW, interval,
	    NSEC_PER_MSEC / 2);
	dispatch_source_set_event_handler(glideWatchdog, ^{ glideWatchdogTick(); });
	dispatch_resume(glideWatchdog);
}

static void
beginGlideEpisode(double now)
{
	glideTimerPaced = 1;
	glideLinkOnTime = 0;
	glideLinkSlowRun = 0;
	glideEpisode.count++;
	glideEpisode.since = now;
	glideEpisode.slowTicks = GLIDE_SLOW_RUN;
	glideEpisode.maxMs = 0;
	for (int i = 0; i < GLIDE_SLOW_RUN; i++)
		glideEpisode.maxMs = MAX(glideEpisode.maxMs, glideSlowMs[i]);
	glideEpisode.timerFrames = glideWatchdogFrames;
	logDisplayLinkSlow(glideFirstTickMs);
	/* Restarting the link may be all it needs; the timer covers it if not.
	 * Not from inside its own draw. */
	dispatch_async(dispatch_get_main_queue(), ^{ restartGlideClock(); });
}

/* A frame the display link is about to draw; NO to skip it (throttled). */
static BOOL
glideLinkTick(double now)
{
	double periodMs = framePeriod() * 1000, ms;

	if (displayLinkThrottle < 0) {
		const char *throttle = getenv("ST_DISPLAYLINK_THROTTLE_MS");
		const char *seconds = throttle ? strchr(throttle, ':') : NULL;
		const char *start = getenv("ST_DISPLAYLINK_START_MS");
		displayLinkThrottle = throttle ? MAX(0.0, atof(throttle) / 1000) : 0;
		if (seconds)
			displayLinkThrottleUntil = now + atof(seconds + 1);
		displayLinkStartDelay = start ? MAX(0.0, atof(start) / 1000) : 0;
	}
	if (!glideLinkLast && now - glideStart < displayLinkStartDelay)
		return NO;
	if (displayLinkThrottle > 0 && glideLinkLast &&
	    (!displayLinkThrottleUntil || now < displayLinkThrottleUntil) &&
	    now - glideLinkLast < displayLinkThrottle)
		return NO;
	if (!glideLinkLast) {
		glideFirstTickMs = (now - glideStart) * 1000;
		glideLateStarts += glideFirstTickMs >= periodMs * GLIDE_SLOW_PERIODS;
		glideLinkLast = now;
		return YES;
	}
	ms = (now - glideLinkLast) * 1000;
	glideLinkLast = now;
	if (glideStats.linkSamples < GLIDE_SAMPLES)
		glideStats.link[glideStats.linkSamples++] = (float)ms;
	if (ms >= periodMs * GLIDE_SLOW_PERIODS) {
		glideLinkOnTime = 0;
		if (glideTimerPaced) {
			glideEpisode.slowTicks++;
			glideEpisode.maxMs = MAX(glideEpisode.maxMs, ms);
		} else if (!glideWatchdogOff) {
			glideSlowMs[glideLinkSlowRun++] = ms;
			if (glideLinkSlowRun == GLIDE_SLOW_RUN)
				beginGlideEpisode(now);
		}
		return YES;
	}
	glideLinkSlowRun = 0;
	if (ms > periodMs * 1.25) {
		glideLinkOnTime = 0;
	} else if (glideTimerPaced && ++glideLinkOnTime >= GLIDE_ONTIME_RUN) {
		glideTimerPaced = 0;
		logDisplayLinkRecovered(now, 0);
	}
	return YES;
}

/* Run the glide clock while a glide or a pending snap needs frames. */
static void
updateSmoothScrollClock(void)
{
	BOOL run = smoothscroll_pending();

	if (run && nativeView) {
		if (!glideActive) {
			glideActive = 1;
			glideLinkLast = 0;
			glideStart = CACurrentMediaTime();
			glideFirstTickMs = -1;
			glideCount++;
			glideStats.lastFrame = 0;
			glideStats.frames = glideStats.linkFrames = 0;
			glideStats.timerFrames = 0;
			glideStats.samples = glideStats.linkSamples = 0;
			glideStats.maxWait = 0;
		}
		startGlideWatchdog();
	} else {
		if (glideActive)
			endGlideStats(CACurrentMediaTime());
		glideActive = 0;
		stopGlideWatchdog();
	}
	runGlideClock(run);
}

/* Frame timing log.  ST_FRAME_LOG=file logs every frame from the start; a
 * running st logs while $TMPDIR/st-frames.log exists (looked for once a
 * second while frames are drawn), so a terminal already in use can be
 * measured: create the file, use the terminal, read it, delete it.  One
 * line per frame, times in ms:
 *
 *   pid start since draw wait shown main tty_bytes parse flags
 *
 * start: CACurrentMediaTime() when drawing began; since: time since the
 * previous frame began; draw: drawing on the main thread, without wait:
 * time blocked for a drawable; shown: from start until the frame was on
 * screen (-1 never shown); main: main-thread CPU used since the previous
 * frame began; tty_bytes / parse: PTY output parsed since then and the
 * time it took.  flags: g the animation clock ran it (glide), v a video
 * frame changed, t output arrived, k a key was pressed. */
#define FRAMELOG_SLOTS 64
#define FRAMELOG_MAX_LINES 200000

typedef struct {
	unsigned long frame;
	double start, since, draw, wait, main, parse;
	unsigned long long bytes;
	char flags[8];
} FrameLogEntry;

static struct {
	FILE *file;
	int opened, fromEnv;
	unsigned long lines;
	double lastCheck, lastStart, lastFlush, lastCPU, lastParse;
	unsigned long long lastBytes;
	thread_act_t thread;
	FrameLogEntry entries[FRAMELOG_SLOTS];
} frameLog;

static double
mainThreadCPU(void)
{
	thread_basic_info_data_t info;
	mach_msg_type_number_t count = THREAD_BASIC_INFO_COUNT;

	if (!frameLog.thread)
		frameLog.thread = mach_thread_self();
	if (thread_info(frameLog.thread, THREAD_BASIC_INFO,
	    (thread_info_t)&info, &count) != KERN_SUCCESS)
		return 0;
	return info.user_time.seconds + info.user_time.microseconds / 1e6 +
	    info.system_time.seconds + info.system_time.microseconds / 1e6;
}

static void
frameLogPresented(unsigned long frame, double presented)
{
	FrameLogEntry *entry = &frameLog.entries[frame % FRAMELOG_SLOTS];

	if (!frameLog.file || entry->frame != frame || !entry->start)
		return;
	fprintf(frameLog.file, "%d %.3f %.2f %.2f %.2f %.2f %.2f %llu %.2f %s\n",
	    (int)getpid(), entry->start * 1000, entry->since, entry->draw,
	    entry->wait, presented > 0 ? (presented - entry->start) * 1000 : -1.0,
	    entry->main, entry->bytes, entry->parse,
	    entry->flags[0] ? entry->flags : "-");
	entry->start = 0;
	if (++frameLog.lines >= FRAMELOG_MAX_LINES && !frameLog.fromEnv) {
		fclose(frameLog.file);
		frameLog.file = NULL;
	}
}

/* Whether frames are being logged; opens or closes the log as its trigger
 * file appears or goes away. */
static int
frameLogActive(double now)
{
	char path[PATH_MAX];
	const char *dir;

	if (!frameLog.opened) {
		const char *env = getenv("ST_FRAME_LOG");
		frameLog.opened = 1;
		if (env && *env && (frameLog.file = fopen(env, "w")))
			frameLog.fromEnv = 1;
	}
	if (!frameLog.fromEnv && now - frameLog.lastCheck >= 1.0) {
		frameLog.lastCheck = now;
		dir = getenv("TMPDIR");
		snprintf(path, sizeof(path), "%s/st-frames.log",
		    dir && *dir ? dir : "/tmp");
		if (access(path, W_OK) == 0) {
			if (!frameLog.file && frameLog.lines < FRAMELOG_MAX_LINES &&
			    (frameLog.file = fopen(path, "a"))) {
				mac_renderer_set_present_hook(frameLogPresented);
				frameLog.lastStart = 0;
			}
		} else if (frameLog.file) {
			fclose(frameLog.file);
			frameLog.file = NULL;
			frameLog.lines = 0;
		}
	}
	if (frameLog.file && frameLog.fromEnv)
		mac_renderer_set_present_hook(frameLogPresented);
	if (frameLog.file && now - frameLog.lastFlush >= 1.0) {
		frameLog.lastFlush = now;
		fflush(frameLog.file);
	}
	return frameLog.file != NULL;
}

static void
frameLogFrame(double start, unsigned long framesBefore, int clocked)
{
	unsigned long frames = mac_renderer_frames();
	double end = CACurrentMediaTime(), cpu = mainThreadCPU();
	double wait = mac_renderer_drawable_wait();
	FrameLogEntry *entry;
	char *flag;

	if (frames == framesBefore)
		return;	/* nothing was drawn (synchronized output) */
	entry = &frameLog.entries[(frames - 1) % FRAMELOG_SLOTS];
	entry->frame = frames - 1;
	entry->start = start;
	entry->since = frameLog.lastStart ? (start - frameLog.lastStart) * 1000 : -1;
	entry->wait = wait * 1000;
	entry->draw = (end - start - wait) * 1000;
	entry->main = frameLog.lastCPU ? (cpu - frameLog.lastCPU) * 1000 : -1;
	entry->bytes = ttyStats.bytes - frameLog.lastBytes;
	entry->parse = (ttyStats.seconds - frameLog.lastParse) * 1000;
	flag = entry->flags;
	if (clocked) *flag++ = 'g';
	if (frameLogFlags & FRAMELOG_VIDEO) *flag++ = 'v';
	if (entry->bytes) *flag++ = 't';
	if (frameLogFlags & FRAMELOG_KEY) *flag++ = 'k';
	if (frameLogFlags & FRAMELOG_WATCHDOG) *flag++ = 'w';
	*flag = '\0';
	frameLogFlags = 0;
	frameLog.lastStart = start;
	frameLog.lastCPU = cpu;
	frameLog.lastBytes = ttyStats.bytes;
	frameLog.lastParse = ttyStats.seconds;
}

@implementation STMetalView

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)becomeFirstResponder { return YES; }

- (instancetype)initWithFrame:(NSRect)frame device:(id<MTLDevice>)device
{
	self = [super initWithFrame:frame device:device];
	if (self) {
		self.delegate = self;
		self.paused = YES;
		self.enableSetNeedsDisplay = YES;
		self.autoResizeDrawable = YES;
		self.colorPixelFormat = MTLPixelFormatBGRA8Unorm;
		self.framebufferOnly = YES;
		self.clearColor = MTLClearColorMake(0, 0, 0, 1);
		self.marked = [NSMutableAttributedString new];
		NSTrackingArea *tracking = [[NSTrackingArea alloc]
		    initWithRect:NSZeroRect
		    options:NSTrackingMouseMoved | NSTrackingActiveInKeyWindow |
		        NSTrackingInVisibleRect | NSTrackingCursorUpdate
		    owner:self userInfo:nil];
		[self addTrackingArea:tracking];
	}
	return self;
}

- (void)glideDraw
{
	[self draw];
}

- (void)glideLinkFired:(id)link
{
	(void)link;
	glideLinkDrawing = 1;
	[self glideDraw];
	glideLinkDrawing = 0;
}

- (void)drawInMTKView:(MTKView *)view
{
	double tick = CACurrentMediaTime();
	/* A display link's frame: the view's, or MTKView's while unpaused. */
	int linked = glideLinkDrawing || (!self.paused && !glideWatchdogDrawing);

	(void)view;
	ttyParseBeforeFrame();
	/* A link tick right after a timer frame is timed but not drawn: two
	 * frames in one refresh fill the drawable queue, and every later frame
	 * of the glide then waits a refresh for a drawable. */
	if (linked && (!glideLinkTick(tick) ||
	    tick - glideWatchdogLast < framePeriod() / 2))
		return;
	int measuring = launchStats.active;
	double begin = measuring ? CACurrentMediaTime() : 0;
	unsigned long frames = measuring ? mac_renderer_frames() : 0;
	/* Frames drawn before the reveal are never shown: ask each one. */
	if (measuring && !launchStats.presented)
		mac_renderer_on_next_present(launchStatsPresented);
	lastFrameTime = CACurrentMediaTime();
	int logging = frameLogActive(lastFrameTime);
	unsigned long committed = logging ? mac_renderer_frames() : 0;
	unsigned long before = mac_renderer_frames();
	drawingFrame = 1;
	draw();
	drawingFrame = 0;
	if (glideActive && mac_renderer_frames() != before) {
		glideStats.frames++;
		if (glideWatchdogDrawing)
			glideStats.timerFrames++;
		else if (linked)
			glideStats.linkFrames++;
		if (glideStats.lastFrame && glideStats.samples < GLIDE_SAMPLES)
			glideStats.interval[glideStats.samples++] =
			    (float)((lastFrameTime - glideStats.lastFrame) * 1000);
		glideStats.lastFrame = lastFrameTime;
		glideStats.maxWait = MAX(glideStats.maxWait,
		    mac_renderer_drawable_wait());
	}
	if (measuring)
		launchStatsFrame(begin, frames);
	if (logging)
		frameLogFrame(lastFrameTime, committed, glideClockRunning);
	updateSmoothScrollClock();
}

- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size
{
	(void)size;
	if (ttyfd >= 0)
		nativeResize(view.bounds.size.width, view.bounds.size.height);
}

- (void)keyDown:(NSEvent *)event { nativeHandleKey(event, 0); }
- (void)keyUp:(NSEvent *)event { nativeHandleKey(event, 1); }

- (void)flagsChanged:(NSEvent *)event
{
	static BOOL rightShiftDown;
	if (event.keyCode == 60) {
		BOOL down = (event.modifierFlags & NSEventModifierFlagShift) != 0;
		if (down && !rightShiftDown)
			handleKeyEvent(XK_Shift_R, nativeModifiers(event), "", 0, 1, 0);
		rightShiftDown = down;
	}
	int inView = nativePointerInView(), x = 0, y = 0;
	if (inView) {
		NSPoint point = [nativeView convertPoint:[nativeWindow
		    convertPointFromScreen:NSEvent.mouseLocation] fromView:nil];
		x = viewColumn(point);
		y = viewRow(point);
	}
	modifierChange(nativeModifiers(event), inView, x, y);
}

- (void)insertText:(id)value replacementRange:(NSRange)range
{
	(void)range;
	NSString *string = [value isKindOfClass:NSAttributedString.class] ?
	    [value string] : value;
	NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
	if (data.length)
		ttywrite(data.bytes, data.length, 1);
	[self unmarkText];
}

- (void)doCommandBySelector:(SEL)selector { (void)selector; }
- (BOOL)hasMarkedText { return self.marked.length > 0; }
- (NSRange)markedRange { return self.hasMarkedText ? NSMakeRange(0, self.marked.length) : NSMakeRange(NSNotFound, 0); }
- (NSRange)selectedRange { return self.markedSelection; }
- (void)setMarkedText:(id)value selectedRange:(NSRange)selected replacementRange:(NSRange)replacement
{
	(void)replacement;
	NSAttributedString *text = [value isKindOfClass:NSAttributedString.class] ?
	    value : [[NSAttributedString alloc] initWithString:value];
	[self.marked setAttributedString:text];
	self.markedSelection = selected;
	macos_request_redraw();
}
/* insertText: calls it for every typed character: without marked text to
 * clear there is nothing to redraw, and the key's own redraw waits for the
 * echo (keyRedraw). */
- (void)unmarkText
{
	if (!self.marked.length)
		return;
	[self.marked.mutableString setString:@""];
	macos_request_redraw();
}
- (NSArray<NSAttributedStringKey> *)validAttributesForMarkedText { return @[]; }
- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)range actualRange:(NSRangePointer)actual
{
	if (actual) *actual = NSMakeRange(NSNotFound, 0);
	(void)range; return nil;
}
- (NSUInteger)characterIndexForPoint:(NSPoint)point { (void)point; return NSNotFound; }
- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actual
{
	(void)range;
	if (actual) *actual = NSMakeRange(0, 0);
	NSRect rect = NSMakeRect(cellX(imeCol), cellY(imeRow),
	    cellWidth(), cellHeight());
	rect = [self convertRect:rect toView:nil];
	return [self.window convertRectToScreen:rect];
}

- (void)copy:(id)sender { (void)sender; clipcopy(NULL); }
- (void)paste:(id)sender { (void)sender; clippaste(NULL); }
- (void)selectAll:(id)sender
{
	(void)sender;
	selstart(0, 0, SNAP_LINE);
	selextend(MAX(0, win.tw / MAX(1, win.cw) - 1), MAX(0, trow() - 1),
	    SEL_REGULAR, 1);
	size_t pngLength = 0;
	unsigned char *png = getselimage(&pngLength);
	xsetsel(getsel());
	xsetimage(png, pngLength);
	clipcopy(NULL);
	macos_request_redraw();
}

- (void)mouseDown:(NSEvent *)event
{
	uint state = nativeModifiers(event), button = Button1;
	pressedButtons |= 1U << (button - 1);
	int x = eventColumn(event), y = eventRow(event);
	if (appGetsMouse(state)) {
		mouseReport(0, button, state, x, y); return;
	}
	if (mouseAction(button, state, 0)) return;
	int snap = event.clickCount >= 3 ? SNAP_LINE :
	    event.clickCount == 2 ? SNAP_WORD : 0;
	selstart(x, y, snap);
	macos_request_redraw();
}

- (void)mouseDragged:(NSEvent *)event
{
	uint state = nativeModifiers(event);
	int x = eventColumn(event), y = eventRow(event);
	if (appGetsMouse(state))
		mouseReport(2, Button1, state, x, y);
	else {
		selextend(x, y, selectionType(state), 0);
		macos_request_redraw();
	}
}

- (void)mouseUp:(NSEvent *)event
{
	uint state = nativeModifiers(event), button = Button1;
	pressedButtons &= ~(1U << (button - 1));
	int x = eventColumn(event), y = eventRow(event);
	if (appGetsMouse(state)) {
		mouseReport(1, button, state, x, y); return;
	}
	if (mouseAction(button, state, 1)) return;
	selextend(x, y, selectionType(state), 1);
	size_t pngLength = 0;
	unsigned char *png = getselimage(&pngLength);
	xsetsel(getsel());
	xsetimage(png, pngLength);
	macos_request_redraw();
}

- (void)rightMouseDown:(NSEvent *)event
{
	uint button = Button3, state = nativeModifiers(event);
	pressedButtons |= 1U << (button - 1);
	if (appGetsMouse(state))
		mouseReport(0, button, state, eventColumn(event), eventRow(event));
	else mouseAction(button, state, 0);
}

- (void)rightMouseDragged:(NSEvent *)event
{
	uint state = nativeModifiers(event);
	if (appGetsMouse(state))
		mouseReport(2, Button3, state, eventColumn(event), eventRow(event));
}

- (void)rightMouseUp:(NSEvent *)event
{
	uint button = Button3, state = nativeModifiers(event);
	pressedButtons &= ~(1U << (button - 1));
	if (appGetsMouse(state))
		mouseReport(1, button, state, eventColumn(event), eventRow(event));
	else mouseAction(button, state, 1);
}

- (void)otherMouseDown:(NSEvent *)event
{
	uint button = event.buttonNumber == 2 ? Button2 : Button3;
	uint state = nativeModifiers(event);
	pressedButtons |= 1U << (button - 1);
	if (appGetsMouse(state))
		mouseReport(0, button, state, eventColumn(event), eventRow(event));
	else mouseAction(button, state, 0);
}

- (void)otherMouseUp:(NSEvent *)event
{
	uint button = event.buttonNumber == 2 ? Button2 : Button3;
	uint state = nativeModifiers(event);
	pressedButtons &= ~(1U << (button - 1));
	if (appGetsMouse(state))
		mouseReport(1, button, state, eventColumn(event), eventRow(event));
	else mouseAction(button, state, 1);
}

- (void)otherMouseDragged:(NSEvent *)event
{
	uint button = event.buttonNumber == 2 ? Button2 : Button3;
	uint state = nativeModifiers(event);
	if (appGetsMouse(state))
		mouseReport(2, button, state, eventColumn(event), eventRow(event));
}

- (void)mouseMoved:(NSEvent *)event
{
	if (IS_SET(MODE_MOUSEMOTION) || IS_SET(MODE_MOUSEMANY))
		mouseReport(2, 12, nativeModifiers(event), eventColumn(event), eventRow(event));
}

- (void)scrollWheel:(NSEvent *)event
{
	double delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.deltaY;
	uint state = nativeModifiers(event);
	if (!appGetsMouse(state) &&
	    nativePreciseScroll(event, state)) {
		macos_request_redraw();
		return;
	}
	if (fabs(delta) < 0.01) return;
	uint button = delta > 0 ? Button4 : Button5;
	int steps = MAX(1, (int)ceil(fabs(delta) / (event.hasPreciseScrollingDeltas ? 8.0 : 1.0)));
	steps = MIN(steps, 8);
	for (int i = 0; i < steps; i++) {
		if (appGetsMouse(state))
			mouseReport(0, button, state, eventColumn(event), eventRow(event));
		else if (!mouseAction(button, state, 0))
			(button == Button4 ? kscrollup : kscrolldown)(&(Arg){.i=1});
	}
	macos_request_redraw();
}

- (void)resetCursorRects
{
	[self addCursorRect:self.bounds cursor:nativeMouseCursor()];
}

/* Sent by the NSTrackingCursorUpdate area when the pointer enters the view;
 * answer with the app-chosen shape rather than the responder chain's. */
- (void)cursorUpdate:(NSEvent *)event
{
	(void)event;
	[nativeMouseCursor() set];
}

@end

/* The keyboard layout's pending dead key (UCKeyTranslate's low 16 bits). */
static UInt32 deadKeyState;

static size_t
nativeTranslate(const UCKeyboardLayout *layout, UInt16 keyCode,
		UInt32 modifiers, UInt32 *state, char *out, size_t size)
{
	UniChar chars[8];
	UniCharCount length = 0;
	if (UCKeyTranslate(layout, keyCode, kUCKeyActionDown, modifiers,
	    LMGetKbdType(), 0, state, LEN(chars), &length, chars) != noErr) {
		*state = 0;
		return 0;
	}
	*state &= 0xFFFF;
	NSString *text = [NSString stringWithCharacters:chars length:length];
	NSUInteger used = 0;
	[text getBytes:out maxLength:size usedLength:&used
	    encoding:NSUTF8StringEncoding options:0
	    range:NSMakeRange(0, text.length) remainingRange:NULL];
	return used;
}

/* Compose keyboard-layout dead keys here, not in the Cocoa text input
 * system: with the Kitty keyboard protocol the key after a dead key is
 * encoded directly and never reaches interpretKeyEvents:. Option (Meta),
 * Control, and Command keep st's own handling. */
static int
nativeDeadKey(NSEvent *event, uint state)
{
	if (state & (Mod1Mask | ControlMask | Mod4Mask)) {
		deadKeyState = 0;
		return 0;
	}
	TISInputSourceRef source = TISCopyCurrentKeyboardLayoutInputSource();
	if (!source) return 0;
	CFDataRef data = TISGetInputSourceProperty(source,
	    kTISPropertyUnicodeKeyLayoutData);
	int handled = 0;
	if (data) {
		const UCKeyboardLayout *layout =
		    (const UCKeyboardLayout *)CFDataGetBytePtr(data);
		UInt32 modifiers = (((state & ShiftMask) ? shiftKey : 0) |
		    ((state & LockMask) ? alphaLock : 0)) >> 8;
		UInt32 pending = deadKeyState, after = deadKeyState, none = 0;
		char composed[64], plain[64];
		size_t composedLength = nativeTranslate(layout, event.keyCode,
		    modifiers, &after, composed, sizeof composed);
		if (pending || after) {
			size_t plainLength = nativeTranslate(layout, event.keyCode,
			    modifiers, &none, plain, sizeof plain), writeLength;
			deadKeyState = after;
			handled = macos_dead_key_press(pending != 0, after != 0,
			    composed, composedLength, plain, plainLength, &writeLength);
			if (writeLength) ttywrite(composed, writeLength, 1);
		}
	}
	CFRelease(source);
	return handled;
}

static void
nativeHandleKey(NSEvent *event, int release)
{
	if (!release)
		frameLogFlags |= FRAMELOG_KEY;
	if (!release && !IS_SET(MODE_KBDLOCK) && !cmdline_active() &&
	    !tisvimnav() && nativeDeadKey(event, nativeModifiers(event))) {
		macos_request_redraw();
		return;
	}
	NSEventModifierFlags flags = event.modifierFlags &
	    NSEventModifierFlagDeviceIndependentFlagsMask;
	unsigned long writes = macos_pty_writes();
	if (!release && macos_is_em_dash_keystroke(event.keyCode,
	    (flags & NSEventModifierFlagShift) != 0,
	    (flags & NSEventModifierFlagOption) != 0,
	    (flags & NSEventModifierFlagControl) != 0,
	    (flags & NSEventModifierFlagCommand) != 0)) {
		ttywrite("\xe2\x80\x94", 3, 1);
		keyRedraw(writes);
		return;
	}
	KeySym symbol = nativeKeysym(event);
	uint state = nativeModifiers(event);
	NSString *characters = (state & Mod1Mask) ?
	    (event.charactersIgnoringModifiers ?: @"") : (event.characters ?: @"");
	NSData *data = [characters dataUsingEncoding:NSUTF8StringEncoding];
	const char *bytes = data.length ? data.bytes : "";
	int consumed = handleKeyEvent(symbol, state, bytes, (int)data.length,
	    release ? 3 : 1, event.isARepeat);
	if (!release && !consumed)
		[nativeView interpretKeyEvents:@[event]];
	keyRedraw(writes);
}

static void
drawMarkedText(void)
{
	if (!nativeView.marked.length || cmdline_active()) return;
	NSString *text = nativeView.marked.string;
	NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
	double x = cellX(imeCol), y = cellY(imeRow);
	double width = mac_renderer_text_width(data.bytes, data.length, 1.0);
	mac_renderer_rect(MAC_LAYER_OVERLAY_BACKGROUND, x, y, width,
	    cellHeight(), indexedColor(defaultbg));
	mac_renderer_text(MAC_LAYER_OVERLAY_TEXT, data.bytes, data.length, x,
	    rowBaseline(imeRow), 1.0, indexedColor(defaultfg));
	mac_renderer_rect(MAC_LAYER_OVERLAY_DECORATION, x, rowBottom(imeRow) - 1,
	    width, 1, indexedColor(defaultcs));
}

static void
scheduleWindowReveal(void)
{
	if (!nativeWindow || windowRevealed)
		return;
	NSUInteger generation = ++windowRevealGeneration;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC),
	    dispatch_get_main_queue(), ^{
		if (generation != windowRevealGeneration || shuttingDown)
			return;
		nativeWindow.alphaValue = 1.0;
		windowRevealed = 1;
	});
}

static void
updateWindowReveal(void)
{
	if (!managedWindowReveal) {
		scheduleWindowReveal();
		return;
	}
	if (!nativeWindow || windowRevealed ||
	    !macos_managed_reveal_ready(managedWindowRevealRequested,
	        nativeWindow.isKeyWindow))
		return;
	nativeWindow.alphaValue = 1.0;
	windowRevealed = 1;
	if (launchStats.active)
		launchStats.revealed = CACurrentMediaTime();
}

@interface STAppDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate>
@end

@implementation STAppDelegate
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender
{ (void)sender; return YES; }
- (BOOL)applicationSupportsSecureRestorableState:(NSApplication *)app
{ (void)app; return YES; }
- (void)applicationWillTerminate:(NSNotification *)note
{ (void)note; cleanupNative(); }
- (void)windowWillClose:(NSNotification *)note
{ (void)note; if (!shuttingDown) [NSApp terminate:nil]; }
- (void)windowDidBecomeKey:(NSNotification *)note
{ (void)note; nativeFocus(1); updateWindowReveal(); }
- (void)windowDidResignKey:(NSNotification *)note
{ (void)note; nativeFocus(0); }
- (void)windowDidMove:(NSNotification *)note
{ (void)note; updateWindowReveal(); }
- (void)windowDidResize:(NSNotification *)note
{ (void)note; updateWindowReveal(); }
- (void)windowDidChangeScreen:(NSNotification *)note
{ (void)note; updateDisplayRate(); }
- (void)windowDidChangeBackingProperties:(NSNotification *)note
{
	(void)note;
	mac_renderer_set_scale(nativeWindow.backingScaleFactor);
	updateCellMetrics();
	nativeResize(nativeView.bounds.size.width, nativeView.bounds.size.height);
	updateWindowReveal();
}
@end

static void
nativeFocus(int focused)
{
	MODBIT(win.mode, focused, MODE_FOCUSED);
	if (IS_SET(MODE_FOCUS))
		ttywrite(focused ? "\033[I" : "\033[O", 3, 0);
	tfulldirt();
	macos_request_redraw();
}

/* At most one frame per display refresh.  Output, video frames and input
 * each asked for a redraw on their own, and a burst of them (a GIF stream
 * arrives in many small batches) drew several frames per refresh: wasted
 * work, and once every drawable was queued for display, nextDrawable
 * blocked the main thread until the next vblank. */
static double
framePeriod(void)
{
	NSInteger fps = nativeView ? nativeView.preferredFramesPerSecond : 0;
	return 1.0 / (fps > 0 ? fps : 60);
}

/* Redraw at least delay seconds from now and a refresh after the last
 * frame; an earlier request moves a pending redraw up.  The timer is strict:
 * macOS defers ordinary timers by up to 100 ms in a throttled process and
 * by a millisecond or so otherwise, and an echo should not wait for that. */
static void
redrawAfter(double delay)
{
	double now, at;

	if (!nativeView || IS_SET(MODE_SYNC)) return;
	now = CACurrentMediaTime();
	at = now + MAX(MAX(0.0, delay), lastFrameTime + framePeriod() - now);
	if (redrawPending && redrawDeadline <= at) return;
	if (!redrawTimer) {
		redrawTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0,
		    DISPATCH_TIMER_STRICT, dispatch_get_main_queue());
		dispatch_source_set_event_handler(redrawTimer, ^{
			redrawPending = 0;
			[nativeView setNeedsDisplay:YES];
		});
		dispatch_resume(redrawTimer);
	}
	redrawPending = 1;
	redrawDeadline = at;
	dispatch_source_set_timer(redrawTimer, dispatch_time(DISPATCH_TIME_NOW,
	    (int64_t)((at - now) * NSEC_PER_SEC)), DISPATCH_TIME_FOREVER, 0);
}

void
macos_request_redraw(void)
{
	redrawAfter(MAX(0.0, minlatency) / 1000);
}

/* After a key event.  One the program was sent is usually echoed within a
 * few milliseconds, and the echo asks for its own redraw: the key's frame
 * waits up to a refresh for it.  Drawn first, it showed nothing new and held
 * the echo to the next refresh. */
static void
keyRedraw(unsigned long writesBefore)
{
	if (macos_pty_writes() != writesBefore)
		redrawAfter(framePeriod());
	else
		macos_request_redraw();
}

void
macos_draw_overlay_rect(double x, double y, double width, double height,
		MacColor color)
{
	mac_renderer_rect(MAC_LAYER_OVERLAY_BACKGROUND, x, y, width, height, color);
}

void
macos_draw_overlay_text(const char *text, size_t len, double x,
		double baseline, double fontScale, MacColor color)
{
	mac_renderer_text(MAC_LAYER_OVERLAY_TEXT, text, len, x, baseline,
	    fontScale, color);
}

double
macos_measure_text(const char *text, size_t len, double fontScale)
{
	return mac_renderer_text_width(text, len, fontScale);
}

void
macos_draw_cmdline_snapshot(const MacCmdlineSnapshot *snapshot)
{
	MacColor bg = macos_parse_color(cmdline_bg_color, indexedColor(defaultbg));
	MacColor fg = macos_parse_color(cmdline_fg_color, indexedColor(defaultfg));
	MacColor error = macos_parse_color(cmdline_err_color, fg);
	MacColor cursor = macos_parse_color(cmdline_cursor_color, indexedColor(defaultcs));
	MacColor border = macos_parse_color(cmdline_border_color, fg);
	MacColor selectedColor = macos_parse_color(cmdline_sel_color, bg);
	mac_renderer_rect(MAC_LAYER_OVERLAY_BACKGROUND, snapshot->x,
	    snapshot->y, snapshot->width, snapshot->height, bg);
	mac_renderer_rect(MAC_LAYER_OVERLAY_DECORATION, snapshot->x,
	    snapshot->y, snapshot->width, cmdline_border_top, border);
	double x = win.cw / 2.0;
	double baseline = snapshot->y + snapshot->baseline;
	if (snapshot->state == 1) {
		mac_renderer_text(MAC_LAYER_OVERLAY_TEXT, &snapshot->prefix, 1,
		    x, baseline, 1.0, fg);
		x += win.cw;
		if (snapshot->mode == 2 && snapshot->input_len > 0) {
			int start = MIN(snapshot->anchor, snapshot->cursor);
			int end = MAX(snapshot->anchor, snapshot->cursor) + 1;
			while (end < snapshot->input_len &&
			    ((unsigned char)snapshot->input[end] & 0xc0) == 0x80) end++;
			double sx = x + mac_renderer_text_width(snapshot->input, start, 1.0);
			double ex = x + mac_renderer_text_width(snapshot->input, end, 1.0);
			mac_renderer_rect(MAC_LAYER_OVERLAY_BACKGROUND, sx,
			    snapshot->y + snapshot->content_y, ex - sx,
			    snapshot->content_height, selectedColor);
		}
		if (snapshot->input_len)
			mac_renderer_text(MAC_LAYER_OVERLAY_TEXT, snapshot->input,
			    snapshot->input_len, x, baseline, 1.0, fg);
		double cursorX = x + mac_renderer_text_width(snapshot->input,
		    MAX(0, snapshot->cursor), 1.0);
		if (snapshot->mode == 0) {
			mac_renderer_rect(MAC_LAYER_OVERLAY_DECORATION, cursorX,
			    snapshot->y + snapshot->content_y, 2,
			    snapshot->content_height, cursor);
		} else {
			mac_renderer_rect(MAC_LAYER_OVERLAY_BACKGROUND, cursorX,
			    snapshot->y + snapshot->content_y, win.cw,
			    snapshot->content_height, cursor);
			if (snapshot->cursor < snapshot->input_len) {
				int length = 1;
				while (snapshot->cursor + length < snapshot->input_len &&
				    ((unsigned char)snapshot->input[snapshot->cursor + length] & 0xc0) == 0x80)
					length++;
				mac_renderer_text(MAC_LAYER_OVERLAY_TEXT,
				    snapshot->input + snapshot->cursor, length,
				    cursorX, baseline, 1.0, bg);
			}
		}
	} else if (snapshot->state == 2) {
		mac_renderer_text(MAC_LAYER_OVERLAY_TEXT, snapshot->error,
		    strlen(snapshot->error), x, baseline, 1.0, error);
	}
}

int sshind_active(void) { return sshIndicator.active; }
int sshind_height(void) { return sshIndicator.active ? sshIndicator.height + 2 * sshind_border_width : 0; }

void
sshind_show(const char *host)
{
	if (!host) return;
	strlcpy(sshIndicator.host, host, sizeof(sshIndicator.host));
	double scale = sshind_font_scale;
	sshIndicator.width = (int)ceil(mac_renderer_text_width(host, strlen(host), scale)) +
	    2 * sshind_padding + 2 * sshind_border_width;
	sshIndicator.height = (int)ceil((mac_renderer_ascent() + mac_renderer_descent()) * scale) +
	    2 * sshind_padding + 2 * sshind_border_width;
	sshIndicator.active = 1;
	macos_request_redraw();
}

void sshind_hide(void) { memset(&sshIndicator, 0, sizeof(sshIndicator)); macos_request_redraw(); }
void sshind_resize(void) { macos_request_redraw(); }

void
sshind_draw(void)
{
	if (!sshIndicator.active) return;
	double x = win.w - sshIndicator.width - sshind_margin;
	double y = sshind_margin;
	MacColor border = macos_parse_color(sshind_border_color, indexedColor(defaultcs));
	MacColor bg = macos_parse_color(sshind_bg_color, indexedColor(defaultbg));
	MacColor fg = macos_parse_color(sshind_fg_color, indexedColor(defaultfg));
	mac_renderer_rect(MAC_LAYER_OVERLAY_BACKGROUND, x, y,
	    sshIndicator.width, sshIndicator.height, border);
	mac_renderer_rect(MAC_LAYER_OVERLAY_BACKGROUND,
	    x + sshind_border_width, y + sshind_border_width,
	    sshIndicator.width - 2 * sshind_border_width,
	    sshIndicator.height - 2 * sshind_border_width, bg);
	double baseline = y + sshind_border_width + sshind_padding +
	    mac_renderer_ascent() * sshind_font_scale;
	mac_renderer_text(MAC_LAYER_OVERLAY_TEXT, sshIndicator.host,
	    strlen(sshIndicator.host), x + sshind_border_width + sshind_padding,
	    baseline, sshind_font_scale, fg);
}

static void
parseToastLines(NativeToast *toast)
{
	toast->lineCount = 0;
	int length = (int)strlen(toast->msg), offset = 0;
	while (offset <= length && toast->lineCount < NOTIF_MAX_LINES) {
		char *newline = strchr(toast->msg + offset, '\n');
		toast->lineOffset[toast->lineCount] = offset;
		toast->lineLength[toast->lineCount] = newline ?
		    (int)(newline - (toast->msg + offset)) : length - offset;
		toast->lineCount++;
		if (!newline) break;
		offset = (int)(newline - toast->msg) + 1;
	}
}

static void
parseToastOptions(NativeToast *toast, const char *raw, const char **body)
{
	toast->timeoutMs = notif_display_ms;
	toast->fontScale = notif_font_scale;
	toast->fg = macos_parse_color(notif_fg_color, indexedColor(defaultfg));
	toast->bg = macos_parse_color(notif_bg_color, indexedColor(defaultbg));
	toast->border = macos_parse_color(notif_border_color, indexedColor(defaultcs));
	const char *separator = strchr(raw, NOTIF_META_SEP);
	if (!separator) { *body = raw; return; }
	*body = separator + 1;
	const char *cursor = raw;
	while (cursor < separator) {
		const char *end = memchr(cursor, NOTIF_META_DELIM, separator - cursor);
		if (!end) end = separator;
		const char *equal = memchr(cursor, '=', end - cursor);
		if (equal) {
			char key[16] = {0}, value[64] = {0};
			size_t keyLength = MIN((size_t)(equal - cursor), sizeof(key) - 1);
			size_t valueLength = MIN((size_t)(end - equal - 1), sizeof(value) - 1);
			memcpy(key, cursor, keyLength);
			memcpy(value, equal + 1, valueLength);
			if (!strcmp(key, "t")) toast->timeoutMs = MAX(1, atoi(value));
			else if (!strcmp(key, "fg")) toast->fg = macos_parse_color(value, toast->fg);
			else if (!strcmp(key, "bg")) toast->bg = macos_parse_color(value, toast->bg);
			else if (!strcmp(key, "b")) toast->border = macos_parse_color(value, toast->border);
			else if (!strcmp(key, "ts")) toast->fontScale = MAX(0.25, atof(value) / usedfontsize);
		}
		cursor = end + 1;
	}
}

void
notif_show(const char *raw)
{
	if (!raw) return;
	if (notifications.count == NOTIF_MAX_TOASTS)
		notifications.count--;
	memmove(&notifications.toasts[1], &notifications.toasts[0],
	    notifications.count * sizeof(NativeToast));
	notifications.count++;
	NativeToast *toast = &notifications.toasts[0];
	memset(toast, 0, sizeof(*toast));
	const char *body;
	parseToastOptions(toast, raw, &body);
	strlcpy(toast->msg, body, sizeof(toast->msg));
	parseToastLines(toast);
	double maxWidth = 0;
	for (int i = 0; i < toast->lineCount; i++)
		maxWidth = MAX(maxWidth, mac_renderer_text_width(
		    toast->msg + toast->lineOffset[i], toast->lineLength[i],
		    toast->fontScale));
	toast->width = (int)ceil(maxWidth) + 2 * notif_padding + 2 * notif_border_width;
	toast->height = (int)ceil(toast->lineCount *
	    (mac_renderer_ascent() + mac_renderer_descent()) * toast->fontScale) +
	    2 * notif_padding + 2 * notif_border_width;
	clock_gettime(CLOCK_MONOTONIC, &toast->shown);
	toast->active = 1;
	macos_request_redraw();
}

void notif_hide(void) { memset(&notifications, 0, sizeof(notifications)); macos_request_redraw(); }
int notif_active(void) { return notifications.count > 0; }

int
notif_check_timeout(struct timespec *now)
{
	int minimum = -1;
	for (int i = notifications.count - 1; i >= 0; i--) {
		NativeToast *toast = &notifications.toasts[i];
		int remaining = toast->timeoutMs - (int)TIMEDIFF((*now), toast->shown);
		if (remaining <= 0) {
			memmove(toast, toast + 1,
			    (notifications.count - i - 1) * sizeof(*toast));
			notifications.count--;
		} else if (minimum < 0 || remaining < minimum) minimum = remaining;
	}
	return minimum;
}

void notif_resize(void) { macos_request_redraw(); }

void
notif_draw(void)
{
	double y = notif_margin + (sshind_active() ? sshind_height() + notif_margin : 0);
	for (int i = 0; i < notifications.count; i++) {
		NativeToast *toast = &notifications.toasts[i];
		double x = win.w - toast->width - notif_margin;
		mac_renderer_rect(MAC_LAYER_OVERLAY_BACKGROUND, x, y,
		    toast->width, toast->height, toast->border);
		mac_renderer_rect(MAC_LAYER_OVERLAY_BACKGROUND,
		    x + notif_border_width, y + notif_border_width,
		    toast->width - 2 * notif_border_width,
		    toast->height - 2 * notif_border_width, toast->bg);
		double baseline = y + notif_border_width + notif_padding +
		    mac_renderer_ascent() * toast->fontScale;
		for (int line = 0; line < toast->lineCount; line++) {
			mac_renderer_text(MAC_LAYER_OVERLAY_TEXT,
			    toast->msg + toast->lineOffset[line],
			    toast->lineLength[line],
			    x + notif_border_width + notif_padding, baseline,
			    toast->fontScale, toast->fg);
			baseline += (mac_renderer_ascent() + mac_renderer_descent()) *
			    toast->fontScale;
		}
		y += toast->height + notif_toast_gap;
	}
}

static void
nativeResize(double width, double height)
{
	win.w = MAX(1, (int)floor(width));
	win.h = MAX(1, (int)floor(height));
	int columns = MAX(1, (win.w - 2 * borderpx) / MAX(1, win.cw));
	int rows = MAX(1, (win.h - 2 * borderpx) / MAX(1, win.ch));
	win.tw = columns * win.cw;
	win.th = rows * win.ch;
	tresize(columns, rows);
	if (ttyfd >= 0) {
		double scale = mac_renderer_scale();
		ttyresize((int)lrint(win.tw * scale), (int)lrint(win.th * scale));
	}
	sshind_resize(); notif_resize(); cmdline_resize();
	tfulldirt();
	macos_request_redraw();
}

static void
buildMenu(void)
{
	NSMenu *menubar = [NSMenu new];
	NSMenuItem *appRoot = [NSMenuItem new];
	[menubar addItem:appRoot];
	NSMenu *appMenu = [NSMenu new];
	NSString *name = NSProcessInfo.processInfo.processName;
	[appMenu addItemWithTitle:[@"About " stringByAppendingString:name]
	    action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
	[appMenu addItem:NSMenuItem.separatorItem];
	[appMenu addItemWithTitle:[@"Quit " stringByAppendingString:name]
	    action:@selector(terminate:) keyEquivalent:@"q"];
	appRoot.submenu = appMenu;

	NSMenuItem *editRoot = [[NSMenuItem alloc] initWithTitle:@"Edit"
	    action:nil keyEquivalent:@""];
	[menubar addItem:editRoot];
	NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
	[edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
	[edit addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
	[edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
	editRoot.submenu = edit;

	NSMenuItem *windowRoot = [[NSMenuItem alloc] initWithTitle:@"Window"
	    action:nil keyEquivalent:@""];
	[menubar addItem:windowRoot];
	NSMenu *windowMenu = [[NSMenu alloc] initWithTitle:@"Window"];
	[windowMenu addItemWithTitle:@"Minimize" action:@selector(performMiniaturize:)
	    keyEquivalent:@"m"];
	[windowMenu addItemWithTitle:@"Toggle Full Screen"
	    action:@selector(toggleFullScreen:) keyEquivalent:@"f"]
	    .keyEquivalentModifierMask = NSEventModifierFlagControl |
	    NSEventModifierFlagCommand;
	windowRoot.submenu = windowMenu;
	NSApp.windowsMenu = windowMenu;
	NSApp.mainMenu = menubar;
}

static void
initializeNativeWindow(int columns, int rows)
{
	usedfont = opt_font ?: (char *)macosDefaultFont;
	fontWidthSpacing = opt_font ? 1.0 : macosDefaultFontWidthSpacing;
	usedfontsize = parseFontSize(usedfont);
	defaultFontSize = usedfontsize;
	id<MTLDevice> device = MTLCreateSystemDefaultDevice();
	if (!device) die("st: Metal is not available\n");
	nativeView = [[STMetalView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)
	    device:device];
	if (!mac_renderer_init((__bridge void *)nativeView, usedfont, usedfontsize))
		die("st: could not initialize Metal renderer\n");
	graphics_set_image_free_callback(freeGraphicsImage, NULL);
	mac_video_init((__bridge void *)device, (__bridge void *)nativeView,
	    videoRedraw);
	smoothscroll_configure(smoothscroll, smoothscroll_ms, smoothscroll_regions);
	/* Smooth-scroll glides run at the display's refresh; updateDisplayRate()
	 * sets it from the window's screen once the window exists. */
	nativeView.preferredFramesPerSecond = 120;
	updateCellMetrics();
	NSSize content = NSMakeSize(2 * borderpx + columns * win.cw,
	    2 * borderpx + rows * win.ch);
	NSRect rect = NSMakeRect(0, 0, content.width, content.height);
	NSUInteger style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
	    NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable |
	    NSWindowStyleMaskFullSizeContentView;
	nativeWindow = [[NSWindow alloc] initWithContentRect:rect styleMask:style
	    backing:NSBackingStoreBuffered defer:NO];
	/* Keep a normal, tilable window but let the terminal fill its title bar. */
	nativeWindow.titleVisibility = NSWindowTitleHidden;
	nativeWindow.titlebarAppearsTransparent = YES;
	nativeWindow.titlebarSeparatorStyle = NSTitlebarSeparatorStyleNone;
	[nativeWindow standardWindowButton:NSWindowCloseButton].hidden = YES;
	[nativeWindow standardWindowButton:NSWindowMiniaturizeButton].hidden = YES;
	[nativeWindow standardWindowButton:NSWindowZoomButton].hidden = YES;
	nativeWindow.movableByWindowBackground = NO;
	nativeWindow.releasedWhenClosed = NO;
	nativeWindow.animationBehavior = NSWindowAnimationBehaviorNone;
	nativeWindow.alphaValue = 0.0;
	nativeWindow.contentView = nativeView;
	nativeWindow.contentResizeIncrements = NSMakeSize(win.cw, win.ch);
	nativeWindow.title = [NSString stringWithUTF8String:opt_title ?: "st"];
	nativeWindow.tabbingMode = NSWindowTabbingModeDisallowed;
	nativeWindow.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
	nativeWindow.delegate = appDelegate;
	[nativeWindow center];
	updateDisplayRate();
	if (opt_has_position) {
		NSScreen *screen = NSScreen.mainScreen;
		NSRect frame = screen.visibleFrame;
		[nativeWindow setFrameTopLeftPoint:NSMakePoint(frame.origin.x + opt_x,
		    NSMaxY(frame) - opt_y)];
	}
	mac_renderer_set_scale(nativeWindow.backingScaleFactor);
	updateCellMetrics();
	win.mode = MODE_VISIBLE;
	win.cursor = cursorshape;
	xloadcols();
	/* Merely publish the window here.  Launch Services or the window manager
	 * decides whether this launch should take focus; forcing activation races
	 * AeroSpace and can pull the user back to this workspace after they leave.
	 * A spare stays ordered out (invisible to AeroSpace) until it is claimed. */
	if (!opt_spare) {
		[nativeWindow orderFront:nil];
		if (NSApp.isActive)
			[nativeWindow makeKeyWindow];
	}
	[nativeWindow makeFirstResponder:nativeView];
	updateWindowReveal();
	setenv("WINDOWID", [[NSString stringWithFormat:@"%ld",
	    nativeWindow.windowNumber] UTF8String], 1);
}

static int
parseGeometry(const char *value)
{
	unsigned int c = cols, rws = rows;
	int x = 0, y = 0;
	int count = sscanf(value, "%ux%u%d%d", &c, &rws, &x, &y);
	if (count < 2) return 0;
	cols = MAX(1, c); rows = MAX(1, rws);
	if (count >= 4) { opt_x = x; opt_y = y; opt_has_position = 1; }
	return 1;
}

static void
usage(void)
{
	die("usage: %s [-adiv] [-c class] [-f font] [-g geometry] "
	    "[-n name] [-o file] [-T title] [-t title] "
	    "[--from-save dir] [--spare | --spare-slot path] "
	    "[[-e] command [args ...]]\n", argv0);
}

static dispatch_source_t
terminationSource(int number)
{
	signal(number, SIG_IGN);
	dispatch_source_t source = dispatch_source_create(
	    DISPATCH_SOURCE_TYPE_SIGNAL, number, 0, dispatch_get_main_queue());
	dispatch_source_set_event_handler(source, ^{ [NSApp terminate:nil]; });
	dispatch_resume(source);
	return source;
}

static void
setupManagedWindowRevealSource(void)
{
	if (!managedWindowReveal)
		return;
	signal(SIGUSR1, SIG_IGN);
	revealSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1,
	    0, dispatch_get_main_queue());
	dispatch_source_set_event_handler(revealSource, ^{
		managedWindowRevealRequested = 1;
		updateWindowReveal();
	});
	dispatch_resume(revealSource);
}

/* PTY output.  A macOS PTY holds about 1 KiB, so a child writing more
 * waits until someone reads: read on the main queue, it waited out every
 * frame drawn and every key handled, and a stream (video, images) slowed
 * to a crawl while the terminal was busy.  A read source on its own queue
 * keeps the PTY drained into a ring; the main queue parses from the ring
 * in batches and asks for one redraw per batch.  A full ring stops the
 * reading, so a child that outpaces st still waits rather than using
 * unbounded memory. */
#define TTY_RING_SIZE (4U << 20)
#define TTY_PARSE_CHUNK (16U << 10)
#define TTY_PARSE_BUDGET 0.008	/* seconds of parsing before yielding */

static struct {
	pthread_mutex_t lock;
	char *data;
	size_t head, length;	/* bytes [head, head + length) mod size */
	int parseQueued, suspended, closed, error;
	dispatch_queue_t queue;
} ttyRing = {PTHREAD_MUTEX_INITIALIZER};

static void ttyParseRing(void *);

/* On ttyRing.queue: drain the PTY until it is empty or the ring is full. */
static void
ttyReadable(void)
{
	for (;;) {
		size_t tail, room;
		ssize_t n;
		int queue = 0;

		pthread_mutex_lock(&ttyRing.lock);
		room = TTY_RING_SIZE - ttyRing.length;
		if (!room) {
			if (!ttyRing.suspended) {
				dispatch_suspend(ttySource);
				ttyRing.suspended = 1;
			}
			pthread_mutex_unlock(&ttyRing.lock);
			return;
		}
		tail = (ttyRing.head + ttyRing.length) % TTY_RING_SIZE;
		room = MIN(room, TTY_RING_SIZE - tail);
		pthread_mutex_unlock(&ttyRing.lock);

		/* Only the reader writes past the tail; the main queue only reads
		 * before it. */
		n = read(ttyfd, ttyRing.data + tail, room);
		if (n < 0 && errno == EINTR)
			continue;
		if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK))
			return;
		pthread_mutex_lock(&ttyRing.lock);
		if (n > 0) {
			ttyRing.length += (size_t)n;
		} else {
			/* End of file or an error: once the ring is parsed, the
			 * main queue handles it as ttyread() would. */
			ttyRing.closed = 1;
			ttyRing.error = n < 0 ? errno : 0;
			if (!ttyRing.suspended) {
				dispatch_suspend(ttySource);
				ttyRing.suspended = 1;
			}
		}
		if (!ttyRing.parseQueued)
			queue = ttyRing.parseQueued = 1;
		pthread_mutex_unlock(&ttyRing.lock);
		if (queue)
			dispatch_async_f(dispatch_get_main_queue(), NULL, ttyParseRing);
		if (n <= 0)
			return;
	}
}

/* On the main queue: parse what the reader queued, for a few milliseconds
 * at most so input and frames are not held up behind a long stream. */
static void
ttyParseRing(void *context)
{
	double begin = CACurrentMediaTime();
	size_t total = 0;
	int closed = 0, error = 0, more = 0;

	(void)context;
	for (;;) {
		size_t take;

		pthread_mutex_lock(&ttyRing.lock);
		take = MIN(MIN(ttyRing.length, TTY_RING_SIZE - ttyRing.head),
		    TTY_PARSE_CHUNK);
		if (!take) {
			closed = ttyRing.closed;
			error = ttyRing.error;
			ttyRing.parseQueued = 0;
			pthread_mutex_unlock(&ttyRing.lock);
			break;
		}
		pthread_mutex_unlock(&ttyRing.lock);
		ttyparse(ttyRing.data + ttyRing.head, take);
		total += take;
		pthread_mutex_lock(&ttyRing.lock);
		ttyRing.head = (ttyRing.head + take) % TTY_RING_SIZE;
		ttyRing.length -= take;
		if (ttyRing.suspended && !ttyRing.closed) {
			ttyRing.suspended = 0;
			dispatch_resume(ttySource);
		}
		pthread_mutex_unlock(&ttyRing.lock);
		if (CACurrentMediaTime() - begin >= TTY_PARSE_BUDGET) {
			more = 1;	/* parseQueued stays set: this is the queued parse */
			break;
		}
	}
	if (more)
		dispatch_async_f(dispatch_get_main_queue(), NULL, ttyParseRing);
	if (total && launchStats.active && !launchStats.output)
		launchStats.output = CACurrentMediaTime();
	ttyStats.bytes += total;
	ttyStats.events++;
	ttyStats.seconds += CACurrentMediaTime() - begin;
	ttyStats.longest = MAX(ttyStats.longest, CACurrentMediaTime() - begin);
	if (total)
		macos_request_redraw();
	if (closed) {
		/* The child closed the PTY (or reading failed): reap it and exit.
		 * Should the child still be running, look again shortly, as a
		 * descriptor readable at end of file would. */
		ttyclosed(error);
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_MSEC),
		    ttyRing.queue, ^{
			pthread_mutex_lock(&ttyRing.lock);
			ttyRing.closed = 0;
			if (ttyRing.suspended) {
				ttyRing.suspended = 0;
				dispatch_resume(ttySource);
			}
			pthread_mutex_unlock(&ttyRing.lock);
		});
	}
}

/*
 * Output the reader has queued is parsed before a frame is drawn, so a frame
 * never shows a screen older than what the app has sent.  Left to its turn
 * on the main queue, the parse could wait out a whole glide: once every glide
 * frame waited most of a refresh for a drawable, the display link's frames
 * ran back to back and the queued parse got in only when the glide paused,
 * so an app scrolling a row per key had its rows applied 3-4 at a time every
 * ~115 ms (Exocortex, a held Ctrl+Y after reversing, Nov 7 2026).
 */
static void
ttyParseBeforeFrame(void)
{
	int waiting;

	if (!ttyRing.data)
		return;
	pthread_mutex_lock(&ttyRing.lock);
	waiting = ttyRing.length > 0 && !ttyRing.closed;
	pthread_mutex_unlock(&ttyRing.lock);
	if (waiting)
		ttyParseRing(NULL);
}

static void
setupTTYSource(void)
{
	if (!ttyRing.data && !(ttyRing.data = malloc(TTY_RING_SIZE)))
		die("st: can't allocate the PTY buffer\n");
	ttyRing.queue = dispatch_queue_create("io.yeyito.st.pty-reader",
	    dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,
	    QOS_CLASS_USER_INTERACTIVE, 0));
	ttySource = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, ttyfd, 0,
	    ttyRing.queue);
	dispatch_source_set_event_handler(ttySource, ^{ ttyReadable(); });
	dispatch_resume(ttySource);
}

static void
setupSources(void)
{
	setupTTYSource();

	if (blinktimeout) {
		blinkSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
		    dispatch_get_main_queue());
		dispatch_source_set_timer(blinkSource,
		    dispatch_time(DISPATCH_TIME_NOW, blinktimeout * NSEC_PER_MSEC),
		    blinktimeout * NSEC_PER_MSEC, 10 * NSEC_PER_MSEC);
		dispatch_source_set_event_handler(blinkSource, ^{
			if (tattrset(ATTR_BLINK)) {
				win.mode ^= MODE_BLINK;
				tsetdirtattr(ATTR_BLINK);
				macos_request_redraw();
			}
			if (childready()) reapchild();
		});
		dispatch_resume(blinkSource);
	}

	persistSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
	    dispatch_get_main_queue());
	dispatch_source_set_timer(persistSource,
	    dispatch_time(DISPATCH_TIME_NOW, (uint64_t)persistinterval * NSEC_PER_MSEC),
	    (uint64_t)persistinterval * NSEC_PER_MSEC, NSEC_PER_SEC);
	dispatch_source_set_event_handler(persistSource, ^{ if (persist_active()) persist_save(); });
	dispatch_resume(persistSource);

	notificationSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
	    dispatch_get_main_queue());
	dispatch_source_set_timer(notificationSource,
	    dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC),
	    50 * NSEC_PER_MSEC, 5 * NSEC_PER_MSEC);
	dispatch_source_set_event_handler(notificationSource, ^{
		if (notif_active()) {
			struct timespec now;
			clock_gettime(CLOCK_MONOTONIC, &now);
			int before = notifications.count;
			notif_check_timeout(&now);
			if (before != notifications.count) macos_request_redraw();
		}
		if (childready()) reapchild();
	});
	dispatch_resume(notificationSource);
}

static void
setupTerminationSources(void)
{
	termSource = terminationSource(SIGTERM);
	interruptSource = terminationSource(SIGINT);
	hangupSource = terminationSource(SIGHUP);
	quitSource = terminationSource(SIGQUIT);
}

/* received: CACurrentMediaTime() when the message had been read. */
static void
handleControlMessage(const char *message, size_t length, double received)
{
	const char *newline = memchr(message, '\n', length);
	if (!newline) return;
	size_t commandLength = newline - message;
	const char *payload = newline + 1;
	size_t payloadLength = length - commandLength - 1;
	if (commandLength == 5 && !memcmp(message, "spawn", 5)) {
		claimSpare(payload, payloadLength, received);
		return;
	}
	char *copy = xmalloc(payloadLength + 1);
	memcpy(copy, payload, payloadLength); copy[payloadLength] = '\0';
	if (commandLength == 6 && !memcmp(message, "notify", 6)) notif_show(copy);
	else if (commandLength == 7 && !memcmp(message, "savecmd", 7))
		persist_set_save_cmd(copy);
	free(copy);
}

static void
startControlSocket(void)
{
	const char *home = getenv("HOME") ?: "/tmp";
	char directory[PATH_MAX];
	snprintf(directory, sizeof(directory), "%s/.runtime/st/st-%d", home, getpid());
	mkdir(directory, 0700);
	snprintf(controlPath, sizeof(controlPath), "%s/control.sock", directory);
	unlink(controlPath);
	controlFD = socket(AF_UNIX, SOCK_STREAM, 0);
	if (controlFD < 0) return;
	fcntl(controlFD, F_SETFL, O_NONBLOCK);
	struct sockaddr_un address = {.sun_family = AF_UNIX};
	strlcpy(address.sun_path, controlPath, sizeof(address.sun_path));
	if (bind(controlFD, (struct sockaddr *)&address, sizeof(address)) < 0 ||
	    listen(controlFD, 8) < 0) {
		close(controlFD); controlFD = -1; return;
	}
	chmod(controlPath, 0600);
	controlSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, controlFD,
	    0, dispatch_get_main_queue());
	dispatch_source_set_event_handler(controlSource, ^{
		for (;;) {
			int client = accept(controlFD, NULL, NULL);
			if (client < 0) break;
			/* A spare's spawn request is latency-critical: read it at
			 * user-interactive QoS. It carries a whole environment, so
			 * allow up to ARG_MAX. */
			dispatch_async(dispatch_get_global_queue(
			    spareWaiting ? QOS_CLASS_USER_INTERACTIVE : QOS_CLASS_UTILITY, 0), ^{
				size_t length;
				char *buffer = control_read_message(client, 1024 * 1024, &length);
				close(client);
				if (!buffer) return;
				double received = CACurrentMediaTime();
				NSData *message = [NSData dataWithBytesNoCopy:buffer
				    length:length freeWhenDone:YES];
				dispatch_async(dispatch_get_main_queue(), ^{
					handleControlMessage(message.bytes, message.length,
					    received);
				});
			});
		}
	});
	dispatch_resume(controlSource);
}

static void
stopControlSocket(void)
{
	if (controlSource) { dispatch_source_cancel(controlSource); controlSource = nil; }
	if (controlFD >= 0) { close(controlFD); controlFD = -1; }
	if (*controlPath) { unlink(controlPath); controlPath[0] = '\0'; }
}

static void
cleanupNative(void)
{
	if (shuttingDown) return;
	shuttingDown = 1;
	stopGlideWatchdog();
	if (glideTimerPaced)
		logDisplayLinkRecovered(CACurrentMediaTime(), 1);
	logLaunchStats(1);
	if (spareWaiting) spare_withdraw(spareSlot, getpid());
	xcleanup();
	if (spareWaiting) {
		/* Never claimed: leave no st-PID directory for orphan restore. */
		char directory[PATH_MAX];
		snprintf(directory, sizeof(directory), "%s/st-%d", spareRuntime,
		    (int)getpid());
		rmdir(directory);
	}
	if (persist_active()) { persist_save(); persist_cleanup(); }
	image_occlusion_clear(&imageOcclusion);
	mac_renderer_destroy();
}

/* -e COMMAND: run it instead of the shell, and restore it as such. */
static void
setTerminalCommand(int argc, char **argv)
{
	opt_cmd = argv;
	if (opt_fromsave) persist_set_ephemeral(1);
	if (argc >= 3 && argv[1][0] == '-' && strchr(argv[1], 'c'))
		persist_set_altcmd(argv[2]);
	else {
		char command[PATH_MAX] = {0}; size_t used = 0;
		for (int i = 0; i < argc && used < sizeof(command) - 1; i++) {
			if (i) command[used++] = ' ';
			size_t n = MIN(strlen(argv[i]), sizeof(command) - used - 1);
			memcpy(command + used, argv[i], n); used += n;
		}
		persist_set_altcmd(command);
	}
}

/* The bundled helpers (st-notify, ...) come first on the shell's PATH. */
static void
prefixResourcePath(void)
{
	NSString *resourceBin = [NSBundle.mainBundle.resourcePath
	    stringByAppendingPathComponent:@"bin"];
	if ([[NSFileManager defaultManager] fileExistsAtPath:resourceBin]) {
		NSString *oldPath = [NSString stringWithUTF8String:getenv("PATH") ?: ""];
		NSString *newPath = [NSString stringWithFormat:@"%@:%@", resourceBin, oldPath];
		setenv("PATH", newPath.UTF8String, 1);
	}
}

/* Start the shell (or -e command) and everything that serves it. */
static void
startTerminalSession(void)
{
	persist_init(getpid());
	persist_register();
	selinit();
	ttyfd = ttynew(opt_line, shell, opt_io, opt_cmd);
	if (macos_pty_start(ttyfd) < 0)
		die("couldn't configure nonblocking PTY output: %s\n",
		    strerror(errno));
	nativeResize(nativeView.bounds.size.width, nativeView.bounds.size.height);
	cmdline_init();
	if (opt_fromsave && persist_get_altcmd()[0] && !persist_is_ephemeral()) {
		ttywrite(persist_get_altcmd(), strlen(persist_get_altcmd()), 1);
		ttywrite("\n", 1, 1);
	}
	setupSources();
	macos_request_redraw();
}

static double
wallclockNow(void)
{
	struct timeval now;
	gettimeofday(&now, NULL);
	return now.tv_sec + now.tv_usec / 1e6;
}

static void
launchStatsPresented(double presented)
{
	if (launchStats.active && presented > 0 && !launchStats.presented)
		launchStats.presented = presented;
}

static void
beginLaunchStats(double received)
{
	memset(&launchStats, 0, sizeof(launchStats));
	launchStats.active = 1;
	launchStats.received = received;
	launchStats.handled = CACurrentMediaTime();
	launchStats.wallclock = wallclockNow() - (launchStats.handled - received);
	launchStats.spareage = sparePublished ?
	    launchStats.wallclock - sparePublished : -1;
	getrusage(RUSAGE_SELF, &launchStats.usage);
}

/* After drawInMTKView's draw(), which began at begin with frames committed. */
static void
launchStatsFrame(double begin, unsigned long frames)
{
	if (mac_renderer_frames() == frames)
		return;
	double end = CACurrentMediaTime(), ms = (end - begin) * 1e3;
	launchStats.frames++;
	launchStats.slow += ms > 33;
	if (ms > launchStats.maxframe)
		launchStats.maxframe = ms;
	if (!launchStats.frame)
		launchStats.frame = end;
	if (!launchStats.content && launchStats.output &&
	    begin >= launchStats.output)
		launchStats.content = end;
}

static double
sinceClaim(double stamp)
{
	return stamp ? (stamp - launchStats.received) * 1e3 : -1;
}

/* Write the launch line: on the timer, or at exit (exiting) if sooner. */
static void
logLaunchStats(int exiting)
{
	if (!launchStats.active)
		return;
	launchStats.active = 0;
	struct rusage usage;
	double load;
	getrusage(RUSAGE_SELF, &usage);
	LaunchLine line;
	launchlog_begin(&line, launchStats.wallclock, getpid(), "st");
	launchlog_put(&line, "cmd", launchStats.command);
	if (launchStats.spareage >= 0)
		launchlog_putf(&line, "spare_age", "%.1f", launchStats.spareage);
	launchlog_ms(&line, "handled", sinceClaim(launchStats.handled));
	launchlog_ms(&line, "ordered", sinceClaim(launchStats.ordered));
	launchlog_ms(&line, "started", sinceClaim(launchStats.started));
	launchlog_ms(&line, "revealed", sinceClaim(launchStats.revealed));
	launchlog_ms(&line, "output", sinceClaim(launchStats.output));
	launchlog_ms(&line, "frame", sinceClaim(launchStats.frame));
	launchlog_ms(&line, "presented", sinceClaim(launchStats.presented));
	launchlog_ms(&line, "content", sinceClaim(launchStats.content));
	launchlog_putf(&line, "frames", "%u", launchStats.frames);
	launchlog_ms(&line, "max_frame", launchStats.maxframe);
	launchlog_putf(&line, "slow", "%u", launchStats.slow);
	launchlog_putf(&line, "pageins", "%ld",
	    usage.ru_majflt - launchStats.usage.ru_majflt);
	launchlog_putf(&line, "faults", "%ld",
	    usage.ru_minflt - launchStats.usage.ru_minflt);
	launchlog_putf(&line, "cpu", "%.0f",
	    (usage.ru_utime.tv_sec - launchStats.usage.ru_utime.tv_sec +
	    usage.ru_stime.tv_sec - launchStats.usage.ru_stime.tv_sec) * 1e3 +
	    (usage.ru_utime.tv_usec - launchStats.usage.ru_utime.tv_usec +
	    usage.ru_stime.tv_usec - launchStats.usage.ru_stime.tv_usec) / 1e3);
	if (getloadavg(&load, 1) == 1)
		launchlog_putf(&line, "load1", "%.2f", load);
	if (exiting)
		launchlog_put(&line, "exited", "1");
	void (^write)(void) = ^{
		char path[PATH_MAX];
		if (launchlog_path(path, sizeof(path)) == 0)
			launchlog_append(path, &line, LAUNCHLOG_LIMIT);
	};
	if (exiting)
		write();
	else
		dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), write);
}

/* The window's and the system's state, for the display-link event lines. */
static void
putDisplayLinkState(LaunchLine *line)
{
	double load;
	struct rusage usage;
	const char *thermal[] = {"nominal", "fair", "serious", "critical"};
	NSProcessInfoThermalState state = NSProcessInfo.processInfo.thermalState;

	launchlog_putf(line, "fps", "%ld",
	    (long)(nativeView ? nativeView.preferredFramesPerSecond : 0));
	if (nativeWindow) {
		launchlog_putf(line, "visible", "%d",
		    (nativeWindow.occlusionState & NSWindowOcclusionStateVisible) != 0);
		launchlog_putf(line, "key", "%d", nativeWindow.isKeyWindow);
		if (@available(macOS 12.0, *))
			launchlog_putf(line, "screen_fps", "%ld",
			    (long)nativeWindow.screen.maximumFramesPerSecond);
	}
	launchlog_putf(line, "active", "%d", NSApp.isActive);
	launchlog_put(line, "thermal", (unsigned)state < LEN(thermal) ?
	    thermal[state] : "?");
	if (@available(macOS 12.0, *))
		launchlog_putf(line, "lowpower", "%d",
		    NSProcessInfo.processInfo.isLowPowerModeEnabled);
	getrusage(RUSAGE_SELF, &usage);
	launchlog_putf(line, "maxrss_mb", "%ld", usage.ru_maxrss / (1024 * 1024));
	if (getloadavg(&load, 1) == 1)
		launchlog_putf(line, "load1", "%.2f", load);
}

/* To launch.log; without a window (the headless harness) to stdout. */
static void
writeDisplayLinkLine(LaunchLine *source, int now)
{
	LaunchLine line = *source;

	if (!nativeWindow) {
		printf("%.*s\n", (int)line.length, line.text);
		fflush(stdout);
		return;
	}
	void (^write)(void) = ^{
		char path[PATH_MAX];
		if (launchlog_path(path, sizeof(path)) == 0)
			launchlog_append(path, &line, LAUNCHLOG_LIMIT);
	};
	if (now)
		write();
	else
		dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), write);
}

/* A slow display link: the intervals that showed it and the state around
 * it, so it can be explained afterwards. */
static void
logDisplayLinkSlow(double firstTickMs)
{
	LaunchLine line;

	if (glideEpisode.count > GLIDE_EPISODES_LOGGED)
		return;
	launchlog_begin(&line, wallclockNow(), getpid(), "st");
	launchlog_put(&line, "event", "displaylink_slow");
	launchlog_putf(&line, "episode", "%u", glideEpisode.count);
	launchlog_put(&line, "cmd", launchStats.command[0] ?
	    launchStats.command : "?");
	launchlog_putf(&line, "link", "%.1f/%.1f/%.1f", glideSlowMs[0],
	    glideSlowMs[1], glideSlowMs[2]);
	launchlog_ms(&line, "first_tick", firstTickMs);
	launchlog_putf(&line, "late_starts", "%lu/%lu", glideLateStarts,
	    glideCount);
	launchlog_putf(&line, "timer_frames", "%lu", glideWatchdogFrames);
	putDisplayLinkState(&line);
	writeDisplayLinkLine(&line, 0);
}

/* The end of a slow-link episode: back on the link, or the window closing. */
static void
logDisplayLinkRecovered(double now, int exiting)
{
	LaunchLine line;

	if (glideEpisode.count > GLIDE_EPISODES_LOGGED)
		return;
	launchlog_begin(&line, wallclockNow(), getpid(), "st");
	launchlog_put(&line, "event", exiting ? "displaylink_slow_at_exit" :
	    "displaylink_recovered");
	launchlog_putf(&line, "episode", "%u", glideEpisode.count);
	launchlog_ms(&line, "duration", (now - glideEpisode.since) * 1000);
	launchlog_putf(&line, "slow_ticks", "%u", glideEpisode.slowTicks);
	launchlog_ms(&line, "max_link", glideEpisode.maxMs);
	launchlog_putf(&line, "timer_frames", "%lu",
	    glideWatchdogFrames - glideEpisode.timerFrames);
	/* 0: nothing slow once the link was restarted (it may have done it). */
	launchlog_putf(&line, "slow_after_restart", "%u",
	    glideEpisode.slowTicks - GLIDE_SLOW_RUN);
	putDisplayLinkState(&line);
	writeDisplayLinkLine(&line, exiting);
}

static int
compareFloats(const void *a, const void *b)
{
	float x = *(const float *)a, y = *(const float *)b;
	return (x > y) - (x < y);
}

/* The p-th percentile of n values, sorting them in place; -1 if none. */
static double
percentileOf(float *values, unsigned n, double p)
{
	if (!n)
		return -1;
	qsort(values, n, sizeof(*values), compareFloats);
	return values[MIN(n - 1, (unsigned)(p / 100 * n))];
}

/* A glide ended: one line if its frames came slowly. */
static void
endGlideStats(double now)
{
	double periodMs = framePeriod() * 1000, p50, p90, max;
	LaunchLine line;

	if (glideStats.samples < 2)
		return;
	p50 = percentileOf(glideStats.interval, glideStats.samples, 50);
	p90 = percentileOf(glideStats.interval, glideStats.samples, 90);
	max = glideStats.interval[glideStats.samples - 1];
	if (p50 <= periodMs * 1.5 && p90 <= periodMs * 4)
		return;
	if (glideStats.logged >= 200 || now - glideStats.lastLogged < 2) {
		glideStats.suppressed++;
		return;
	}
	glideStats.logged++;
	glideStats.lastLogged = now;
	launchlog_begin(&line, wallclockNow(), getpid(), "st");
	launchlog_put(&line, "event", "glide_slow");
	launchlog_put(&line, "cmd", launchStats.command[0] ?
	    launchStats.command : "?");
	launchlog_ms(&line, "duration", (now - glideStart) * 1000);
	launchlog_putf(&line, "frames", "%u", glideStats.frames);
	launchlog_putf(&line, "by_link", "%u", glideStats.linkFrames);
	launchlog_putf(&line, "by_timer", "%u", glideStats.timerFrames);
	launchlog_ms(&line, "p50", p50);
	launchlog_ms(&line, "p90", p90);
	launchlog_ms(&line, "max", max);
	launchlog_ms(&line, "link_p50", percentileOf(glideStats.link,
	    glideStats.linkSamples, 50));
	launchlog_ms(&line, "first_tick", glideFirstTickMs);
	launchlog_ms(&line, "max_wait", glideStats.maxWait * 1000);
	launchlog_putf(&line, "timer_paced", "%d", glideTimerPaced);
	launchlog_putf(&line, "watchdog", "%d", glideWatchdogOff != 1);
	if (glideStats.suppressed)
		launchlog_putf(&line, "suppressed", "%u", glideStats.suppressed);
	glideStats.suppressed = 0;
	putDisplayLinkState(&line);
	writeDisplayLinkLine(&line, 0);
}

static void
publishSpare(void)
{
	char stamp[64];
	const char *executable = NSBundle.mainBundle.executablePath.fileSystemRepresentation;
	if (spare_exe_stamp(executable, stamp, sizeof(stamp)) < 0)
		die("st: cannot stat %s\n", executable);
	switch (spare_publish(spareSlot, getpid(),
	    (unsigned long)nativeWindow.windowNumber, stamp)) {
	case 1:
		sparePublished = wallclockNow();
		break;
	case 0: /* another spare is already waiting; cleanupNative tidies up */
		spareWaiting = 1;
		[NSApp terminate:nil];
		return;
	default:
		die("st: cannot publish the spare slot %s\n", spareSlot);
	}
	spareWaiting = 1;
	/* An app without visible windows is App Nap's prime target (throttled
	 * timers and I/O), but a claim must be answered at once. */
	spareActivity = [NSProcessInfo.processInfo
	    beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep
	    reason:@"warm spare waiting to be claimed"];
	/* A slot that stops naming this process (replaced after a race, or
	 * claimed by a launcher that died before sending its request) means
	 * nobody will ever claim it: exit instead of idling forever. */
	spareCheckSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
	    dispatch_get_main_queue());
	dispatch_source_set_timer(spareCheckSource,
	    dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC), 60 * NSEC_PER_SEC,
	    5 * NSEC_PER_SEC);
	dispatch_source_set_event_handler(spareCheckSource, ^{
		if (spareWaiting && !spare_holds_slot(spareSlot, getpid()))
			[NSApp terminate:nil];
	});
	dispatch_resume(spareCheckSource);
}

/* The launcher has claimed this spare: become the requested terminal. */
static void
claimSpare(const char *payload, size_t length, double received)
{
	SpareRequest request;
	if (!spareWaiting || spare_parse_request(payload, length, &request) < 0)
		return;
	beginLaunchStats(received);
	spareWaiting = 0;
	if (spareCheckSource) {
		dispatch_source_cancel(spareCheckSource);
		spareCheckSource = nil;
	}
	spare_withdraw(spareSlot, getpid());
	if (spareActivity) {
		[NSProcessInfo.processInfo endActivity:spareActivity];
		spareActivity = nil;
	}

	/* The launcher's environment, not that of whoever booted the spare; then
	 * what st itself exports, exactly as a cold launch would. */
	spare_apply_environment(&request);
	macos_init_utf8_locale();
	setenv("WINDOWID", [[NSString stringWithFormat:@"%ld",
	    nativeWindow.windowNumber] UTF8String], 1);
	prefixResourcePath();
	if (request.cwd && chdir(request.cwd) < 0) {
		const char *home = getenv("HOME");
		if (home) chdir(home);
	}
	if (request.argc > 0) {
		char **argv = xmalloc((request.argc + 1) * sizeof(*argv));
		for (int i = 0; i < request.argc; i++) argv[i] = xstrdup(request.argv[i]);
		argv[request.argc] = NULL;
		setTerminalCommand(request.argc, argv);
	}
	const char *program = opt_cmd ? opt_cmd[0] : getenv("SHELL");
	program = program && strrchr(program, '/') ? strrchr(program, '/') + 1
	    : program ? program : "sh";
	strlcpy(launchStats.command, program, sizeof(launchStats.command));
	opt_title = request.title ? xstrdup(request.title)
	    : (opt_line || !opt_cmd) ? "st" : opt_cmd[0];
	nativeWindow.title = [NSString stringWithUTF8String:opt_title];
	spare_free_request(&request);

	/* Show first: the window manager detects the window while the shell
	 * starts. The app is inactive, so plain orderFront: would be ignored. */
	[nativeWindow orderFrontRegardless];
	launchStats.ordered = CACurrentMediaTime();
	startTerminalSession();
	launchStats.started = CACurrentMediaTime();
	updateWindowReveal();
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
	    LAUNCH_STATS_SECONDS * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
		logLaunchStats(0);
	});
}

extern char **environ;
/* libsystem's, declared in its private spawn header. */
int posix_spawnattr_setprocesstype_np(posix_spawnattr_t *, const int);
#define POSIX_SPAWN_PROC_TYPE_APP_DEFAULT 0x100

/* A process started by a background one (a LaunchAgent with ProcessType
 * Background, such as the Exocortex daemon, and everything it runs, like
 * `aerospace spawn` from an agent's shell) inherits its process type: every
 * thread clamped to background QoS at priority 4, ordinary timers up to
 * 100 ms late, for the window's whole life, focused or not.  Typing echoed
 * up to 70 ms late, and the shell and its programs inherit it too.  Execute
 * st again in place, same pid, as an app. */
static void
leaveBackgroundProcessType(char *argv[])
{
	char path[PATH_MAX];
	uint32_t size = sizeof(path);
	posix_spawnattr_t attributes;

	if (getenv("ST_LEFT_BACKGROUND")) {
		unsetenv("ST_LEFT_BACKGROUND");	/* once: never loop */
		return;
	}
	if (qos_class_self() > QOS_CLASS_UTILITY ||
	    _NSGetExecutablePath(path, &size) != 0)
		return;
	setenv("ST_LEFT_BACKGROUND", "1", 1);
	posix_spawnattr_init(&attributes);
	posix_spawnattr_setflags(&attributes, POSIX_SPAWN_SETEXEC);
	posix_spawnattr_setprocesstype_np(&attributes,
	    POSIX_SPAWN_PROC_TYPE_APP_DEFAULT);
	posix_spawn(NULL, path, NULL, &attributes, argv, environ);
	/* Still here: it failed; carry on as we are. */
	posix_spawnattr_destroy(&attributes);
	unsetenv("ST_LEFT_BACKGROUND");
}

int
main(int argc, char *argv[])
{
	leaveBackgroundProcessType(argv);
	/* Parse native long options before suckless arg.h. */
	for (int i = 1; i < argc; i++) {
		if (!strcmp(argv[i], "--from-save") && i + 1 < argc) {
			opt_fromsave = argv[i + 1];
			memmove(&argv[i], &argv[i + 2], (argc - i - 1) * sizeof(*argv));
			argc -= 2; break;
		}
		if (!strcmp(argv[i], "--spare")) {
			opt_spare = 1;
			memmove(&argv[i], &argv[i + 1], (argc - i) * sizeof(*argv));
			argc--; i--; continue;
		}
		if (!strcmp(argv[i], "--spare-slot") && i + 1 < argc) {
			opt_spare = 1; opt_spareslot = argv[i + 1];
			memmove(&argv[i], &argv[i + 2], (argc - i - 1) * sizeof(*argv));
			argc -= 2; i--; continue;
		}
		if (!strcmp(argv[i], "--from-orphan")) {
			opt_fromorphan = 1;
			memmove(&argv[i], &argv[i + 1], (argc - i) * sizeof(*argv));
			argc--; break;
		}
	}

	ARGBEGIN {
	case 'a': allowaltscreen = 0; break;
	case 'c': opt_class = EARGF(usage()); break;
	case 'e': if (argc > 0) --argc, ++argv; goto run;
	case 'f': opt_font = EARGF(usage()); break;
	case 'g': if (!parseGeometry(EARGF(usage()))) usage(); break;
	case 'i': opt_fixed = 1; break;
	case 'o': opt_io = EARGF(usage()); break;
	case 'l': opt_line = EARGF(usage()); break;
	case 'n': opt_name = EARGF(usage()); break;
	case 't': case 'T': opt_title = EARGF(usage()); break;
	case 'w': opt_embed = EARGF(usage()); break;
	case 'd': debug_mode = 1; break;
	case 'v': die("%s " VERSION "\n", argv0); break;
	default: usage();
	} ARGEND;

run:
	(void)opt_class; (void)opt_embed; (void)opt_name; (void)opt_fixed;
	if (opt_spare) {
		/* The launcher supplies directory, command and title at claim time. */
		opt_fromsave = NULL; opt_fromorphan = 0; argc = 0;
	}
	if (argc > 0) setTerminalCommand(argc, argv);
	if (!opt_title) opt_title = (opt_line || !opt_cmd) ? "st" : opt_cmd[0];
	if (!macos_init_utf8_locale())
		die("st: could not initialize a UTF-8 locale\n");
	cols = MAX(cols, 1); rows = MAX(rows, 1);
	tnew(cols, rows);
	if (opt_fromorphan && !opt_fromsave) {
		const char *orphan = persist_find_orphan();
		if (orphan) opt_fromsave = (char *)orphan;
	}
	if (opt_fromsave) persist_restore(opt_fromsave, &cols, &rows);

	[NSApplication sharedApplication];
	[NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
	/* A spare is always revealed by its launcher's SIGUSR1 handshake. */
	managedWindowReveal = macos_consume_managed_reveal() || opt_spare;
	setupManagedWindowRevealSource();
	appDelegate = [STAppDelegate new];
	NSApp.delegate = appDelegate;
	buildMenu();
	initializeNativeWindow(cols, rows);
	prefixResourcePath();
	setupTerminationSources();
	if (opt_spare) {
		if (spare_runtime_dir(spareRuntime, sizeof(spareRuntime)) < 0)
			die("st: cannot create the runtime directory\n");
		if (opt_spareslot)
			strlcpy(spareSlot, opt_spareslot, sizeof(spareSlot));
		else
			snprintf(spareSlot, sizeof(spareSlot), "%s/spare", spareRuntime);
		startControlSocket();
		/* Publish once the run loop is serving requests, so the window
		 * manager can register this app before anyone claims it. */
		dispatch_async(dispatch_get_main_queue(), ^{ publishSpare(); });
	} else {
		startTerminalSession();
		startControlSocket();
	}
	[NSApp run];
	cleanupNative();
	return 0;
}
