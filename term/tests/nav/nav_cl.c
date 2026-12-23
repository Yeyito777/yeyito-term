/* cmdline.c, and what is inside it for nav_c.c. */
#define ST_NATIVE_MACOS
#include <wchar.h>
#include "../../../st.h"
extern void ref_update(void);
static void ref_execute(const char *p, int dir) { search_execute(p, dir); ref_update(); }
static void ref_dirt(void) { tfulldirt(); ref_update(); }
#define search_execute ref_execute
#define tfulldirt ref_dirt
#include "../../../cmdline.c"
void macos_request_redraw(void) { }
void macos_draw_cmdline_snapshot(const MacCmdlineSnapshot *s) { }
double mac_renderer_ascent(void) { return 8; }
double mac_renderer_descent(void) { return 2; }

void
ref_cl(char *out)
{
	int i;
	out += sprintf(out, "line %d %d %c input ", cl.state, cl.cmd_mode, cl.prefix ? cl.prefix : '-');
	for (i = 0; i < cl.input_len; i++) out += sprintf(out, "%02x", (unsigned char)cl.input[i]);
	out += sprintf(out, " at %d anchor %d pend %d %d %d f ", cl.cursor, cl.anchor, cl.pending_op, cl.pending_textobj, cl.pending_f);
	for (i = 0; i < cl.last_f_len; i++) out += sprintf(out, "%02x", (unsigned char)cl.last_f_char[i]);
	out += sprintf(out, " %d hist %d %d", cl.last_f_dir, cl.hist_count, cl.hist_pos);
	if (cl.state == CMDLINE_ERROR) {
		out += sprintf(out, " error ");
		for (i = 0; cl.errmsg[i]; i++) out += sprintf(out, "%02x", (unsigned char)cl.errmsg[i]);
	}
}

/* In normal mode the C can stop inside the last character, after which x cuts it
 * in two; the C! goes to its beginning. */
void
ref_snap(void)
{
	while (cl.cmd_mode && cl.cursor > 0 && cl.cursor < cl.input_len && (cl.input[cl.cursor] & 0xc0) == 0x80) cl.cursor--;
}
