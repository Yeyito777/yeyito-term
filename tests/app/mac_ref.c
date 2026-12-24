/* The key and mouse code of the C st for macOS, on any system: run.sh cuts the
 * functions that need nothing of macOS out of macos/backend.m, as they are, into
 * mac_parts.h. What it sends and calls goes to stdout, as input_ref.c does. */
#define __APPLE__ 1
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "st.h"
#include "win.h"
#include "macos/native.h"
#include "vimnav.h"
#include "macos/keysyms.h"
#include "macos/text_input.h"
#define IS_SET(flag) ((win.mode & (flag)) != 0)

typedef struct { uint mod; KeySym keysym; void (*func)(const Arg *); const Arg arg; } Shortcut;
typedef struct { uint mod; uint button; void (*func)(const Arg *); const Arg arg; uint release; } MouseShortcut;
typedef struct { KeySym k; uint mask; char *s; signed char appkey; signed char appcursor; } Key;

TermWindow win;
VimNav vimnav;
static int altscreen, nav, navtakes, line_open;
static uint pressedButtons;

/* Writes that follow one another count as one. */
static int writing;
void ttywrite(const char *s, size_t n, int echo)
{
	if (!writing) printf("write %d ", echo);
	writing = 1;
	for (size_t i = 0; i < n; i++) printf("%02x", (unsigned char)s[i]);
}
int tisaltscreen(void) { return altscreen; }
int tisvimnav(void) { return nav; }
int vimnav_handle_key(ulong k, uint state) { printf("nav %lu %u\n", k, state); return navtakes; }
void vimnav_exit(void) { printf("nav exit\n"); }
void vimnav_force_enter(void) { printf("nav enter\n"); }
void tfulldirt(void) { }
int cmdline_active(void) { return line_open; }
int cmdline_handle_key(KeySym k, uint state, const char *buf, int len) { printf("line %lu %u %d\n", k, state, len); return 1; }
void kscrollup(const Arg *a) { printf("up %d\n", a->i); }
void kscrolldown(const Arg *a) { printf("down %d\n", a->i); }
void sendbreak(const Arg *a) { (void)a; printf("break\n"); }
void toggleprinter(const Arg *a) { (void)a; printf("printer\n"); }
void printscreen(const Arg *a) { (void)a; printf("printscreen\n"); }
void printsel(const Arg *a) { (void)a; printf("printsel\n"); }
static void zoom(const Arg *a) { printf("zoom %d\n", (int)a->f); }
static void zoomreset(const Arg *a) { (void)a; printf("zoomreset\n"); }
static void clipcopy(const Arg *a) { (void)a; printf("copy\n"); }
void clippaste(const Arg *a) { (void)a; printf("paste\n"); }
static void selpaste(const Arg *a) { (void)a; printf("selpaste\n"); }
static void numlock(const Arg *a) { (void)a; win.mode ^= MODE_NUMLOCK; }
static void ttysend(const Arg *a) { ttywrite(a->s, strlen(a->s), 1); }
static void x5522paste(void) { printf("5522 0\n"); }
void macos_request_redraw(void) { }
#include "config.h"
#include "mac_parts.h"

/* What event.characters is with Control and with Control+Shift, as macOS gave
 * it (Dec 2026, an English layout); input_test.cbang has the keys. */
static const int controls[] = { 1,1, 3,3, '1','1', '2',0, '3','3', '4','4', '5','5', '6',30, '7','7', '8','8', '9','9', '0','0',
	'=','=', 31,31, 29,29, 27,27, 28,28, '\'','\'', ';',';', ',',',', '/','/', '.','.', 0,0, '`','`' };

int main(int argc, char **argv)
{
	FILE *f = fopen(argv[1], "rb");
	int r[16];
	(void)argc;
	ignoremod |= LockMask;		/* the C! is not put off by caps lock */
	for (int at = 0; fread(r, sizeof(r), 1, f) == 1; at++) {
		char text[8] = {0};
		uint state = r[4], button = r[3];
		printf("# %d\n", at);
		if (r[0] == 0) {
			win.w = r[1]; win.h = r[2]; win.tw = r[3]; win.th = r[4]; win.cw = r[5]; win.ch = r[6];
			continue;
		}
		win.mode = r[1];
		altscreen = r[2] & 1; nav = r[2] >> 1 & 1; vimnav.forced = r[2] >> 2 & 1; navtakes = r[2] >> 3 & 1; line_open = r[2] >> 4 & 1;
		for (int i = 0; i < 6; i++) text[i] = r[10 + i];
		/* Points become cells elsewhere; the test's cells are its points. */
		int x = r[5] / 20, y = r[6] / 40;
		switch (r[0]) {
		case 1:
			/* What it does not handle AppKit gets: typed text comes back as insertText:. */
			if (!handleKeyEvent(r[3], state, text, r[9], 1, r[8] & 1) && r[9] && !(state & Mod4Mask) &&
			    (unsigned char)text[0] >= 32 && text[0] != 127)
				ttywrite(text, r[9], 1);
			break;
		case 2: handleKeyEvent(r[3], state, text, r[9], 3, 0); break;
		case 3:
			pressedButtons |= 1U << (button - 1);
			if (appGetsMouse(state)) mouseReport(0, button, state, x, y);
			else if (!mouseAction(button, state, 0) && button == 1) printf("selstart %d %d %d\n", x, y, r[7] >= 2000000 ? SNAP_LINE : r[7] >= 1000000 ? SNAP_WORD : 0);
			break;
		case 4:
			pressedButtons &= ~(1U << (button - 1));
			if (appGetsMouse(state)) mouseReport(1, button, state, x, y);
			else if (!mouseAction(button, state, 1) && button == 1) printf("selextend %d %d %d 1\n", x, y, selectionType(state));
			break;
		case 5:
			if (!pressedButtons) { if (IS_SET(MODE_MOUSEMOTION) || IS_SET(MODE_MOUSEMANY)) mouseReport(2, 12, state, x, y); }
			else if (appGetsMouse(state)) mouseReport(2, 1, state, x, y);
			else if (pressedButtons & 1) printf("selextend %d %d %d 0\n", x, y, selectionType(state));
			break;
		case 6: modifierChange(state, IS_SET(MODE_FOCUSED), x, y); break;
		}
		if (writing) printf("\n");
		writing = 0;
	}
	for (size_t i = 0; i < LEN(controls); i++) printf("control %d\n", controls[i]);
	return 0;
}
