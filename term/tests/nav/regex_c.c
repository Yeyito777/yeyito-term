/* The C st's search on random patterns and lines, for regex.cbang to equal.
 *   regex_c gen SEED N > cases     regex_c run < cases > answers
 * A case is a line with the pattern and a line with the text. */
#define _GNU_SOURCE
#include <locale.h>
#include <stdlib.h>
#include <setjmp.h>
#include <signal.h>
#include <unistd.h>
#include "../../../st.h"
#include "../../../vimnav.h"
VimNav vimnav;
int debug_mode = 0;
unsigned int search_match_bg = 264;
void tfulldirt(void) { }
size_t utf8encode(Rune u, char *c)
{
	if (u < 0x80) { c[0] = u; return 1; }
	if (u < 0x800) { c[0] = 0xC0 | (u >> 6); c[1] = 0x80 | (u & 0x3F); return 2; }
	if (u < 0x10000) { c[0] = 0xE0 | (u >> 12); c[1] = 0x80 | ((u >> 6) & 0x3F); c[2] = 0x80 | (u & 0x3F); return 3; }
	c[0] = 0xF0 | (u >> 18); c[1] = 0x80 | ((u >> 12) & 0x3F); c[2] = 0x80 | ((u >> 6) & 0x3F); c[3] = 0x80 | (u & 0x3F);
	return 4;
}
#include "../../../search.c"
Term_search term;

/* glibc crashes on a few patterns with \\1, and takes forever over others. */
static sigjmp_buf back;
static void crashed(int s) { (void)s; siglongjmp(back, 1); }

static int rnd(int n) { return random() % n; }
static const char *chars[] = { "a", "a", "b", "b", "c", "A", "1", "2", "_", " ", " ", "-", ".", "/", "é", "日", "😀", "ß", "x" };
#define PICK(a) (a)[rnd(sizeof(a) / sizeof((a)[0]))]
static int refs;
/* glibc gets assertions inside a repeated group wrong (and can crash): a pattern
 * has either assertions or repeated groups. */
static int anchors;

static void bracket(void)
{
	static const char *in[] = { "a", "b", "a-c", "0-9", "[:alpha:]", "[:digit:]", "[:space:]", "[:upper:]", "[:punct:]", "[:alnum:]",
		"[:lower:]", "[:print:]", "[:graph:]", "[:blank:]", "[:xdigit:]", "[:cntrl:]", "é", "日", "\\", "^", "[", "[=a=]", "[.b.]", " ", "_", "😀", "A-z", "*", "$", "." };
	int n = 1 + rnd(3);
	printf("[");
	if (!rnd(3)) printf("^");
	if (!rnd(12)) printf("]");
	while (n--) printf("%s", PICK(in));
	if (!rnd(12)) printf("-");
	printf("]");
}

static void re(int d)
{
	static const char *odd[] = { ".", ".", "\\w", "\\W", "\\s", "\\S", "\\.", "\\*", "\\/", "\\a" };
	static const char *anchor[] = { "^", "$", "\\b", "\\B", "\\<", "\\>", "\\`", "\\'" };
	static const char *rep[] = { "*", "+", "?", "{2}", "{1,3}", "{0,2}", "{,2}", "{1,}", "{0}", "**" };
	int n = 1 + rnd(3);
	while (n--) {
		int k = rnd(20), group = 0;
		if (k < 9) printf("%s", PICK(chars));
		else if (k < 12) printf("%s", PICK(odd));
		else if (k < 14) bracket();
		else if (k < 15 && anchors) { printf("%s", PICK(anchor)); continue; }
		else if (d > 0 && k < 18) { group = 1; printf("("); re(d - 1); if (!rnd(2)) { printf("|"); if (rnd(6)) re(d - 1); } printf(")"); }
		else if (refs && k < 19) printf("\\1");
		else printf("%s", PICK(chars));
		if (!rnd(3) && !(group && anchors)) printf("%s", PICK(rep));
	}
	if (d == 2 && !rnd(6)) { printf("|"); re(1); }
}

static void gen(int n)
{
	static const char garbage[] = "a*+?{}()[]|^$\\.1,2-:=b";
	while (n--) {
		int k = rnd(12), i;
		refs = !rnd(12); anchors = rnd(2);
		if (refs) { printf("("); re(1); printf(")"); re(2); }
		else if (k == 0) for (i = 1 + rnd(8); i > 0; i--) putchar(garbage[rnd(sizeof(garbage) - 1)]);
		else re(2);
		printf("\n");
		for (i = rnd(25); i > 0; i--) printf("%s", PICK(chars));
		printf("%s\n", rnd(2) ? "  " : "");
	}
}

int main(int argc, char **argv)
{
	static char pat[4096], text[4096];
	static Glyph g[4096];
	Line line = g;
	setlocale(LC_CTYPE, "en_US.UTF-8");
	if (argc > 3) { srandom(atoi(argv[2])); gen(atoi(argv[3])); return 0; }
	term.line = &line; term.row = 1;
	signal(SIGSEGV, crashed); signal(SIGABRT, crashed); signal(SIGALRM, crashed);
	while (fgets(pat, sizeof pat, stdin) && fgets(text, sizeof text, stdin)) {
		int cols = 0, i, col;
		wchar_t w;
		char *p = text;
		pat[strcspn(pat, "\n")] = 0; text[strcspn(text, "\n")] = 0;
		while (*p) { int n = mbtowc(&w, p, 8); if (n < 1) break; g[cols++].u = w; p += n; }
		if (!cols) g[cols++].u = ' ';
		term.col = cols;
		if (sigsetjmp(back, 1)) { printf(" glibc\n"); continue; }
		alarm(2);
		if (!pat[0] || regcomp(&sr.regex, pat, REG_EXTENDED)) { printf("bad\n"); continue; }
		sr.compiled = 1;
		compute_line_matches(0);
		printf("%d", sr.cache_count);
		for (i = 0; i < sr.cache_count; i++) printf(" %d-%d", sr.cache_ranges[i].start, sr.cache_ranges[i].end);
		for (i = 0; i <= cols; i += 3) printf(" %d", find_match_on_line(0, i, &col) ? col : -1);
		for (i = 0; i <= cols; i += 3) printf(" %d", find_match_on_line_reverse(0, i, &col) ? col : -1);
		printf("\n");
	}
	return 0;
}
