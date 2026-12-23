/* persist.c as it is, saving a terminal full of random cells: persist_ref SEED
 * OUT. HOME says where to. The save's directory goes to stdout, the cells to OUT
 * in the form persist_test.cbang prints them. */
#include "persist.c"
Term term;
void xsetdwmsaveargv(const char *s) { (void)s; }
void tresize(int c, int r) { (void)c; (void)r; }
void tfulldirt(void) { }
void *xmalloc(size_t n) { return malloc(n); }

static void line(FILE *f, Line l)
{
	uint32_t h = 2166136261u;
	for (int x = 0; x < term.col; x++) {
		uint32_t v[4] = { l[x].u, l[x].mode, l[x].fg, l[x].bg };
		for (int i = 0; i < 4; i++) h = (h ^ v[i]) * 16777619u;
	}
	fprintf(f, "%d\n", (int)h);
}

static Line fresh(void)
{
	Line l = calloc(term.col, sizeof(Glyph));
	int text = rand() % (term.col + 1);
	Glyph g = { ' ', 0, 256, 257 };
	for (int x = 0; x < term.col; x++) {
		if (rand() % 9 == 0) { g.mode = rand() & 0x3fff; g.fg = rand() % 3 ? rand() % 260 : rand() | 1 << 24; g.bg = 257 - rand() % 2; }
		if (x >= text) g = (Glyph){ ' ', 0, 256, 257 };
		else g.u = rand() % 8 ? 32 + rand() % 95 : rand() % 0x20000;
		l[x] = g;
	}
	return l;
}

int main(int argc, char **argv)
{
	FILE *f = fopen(argv[2], "w");
	int seed = atoi(argv[1]);
	(void)argc;
	srand(seed);
	term.col = term.maxcol = 1 + rand() % 230;
	term.row = 1 + rand() % 70;
	term.histn = seed % 4 == 0 ? HISTSIZE : rand() % 3000;
	term.histi = rand() % HISTSIZE;
	term.line = calloc(term.row, sizeof(Line));
	term.alt = calloc(term.row, sizeof(Line));
	term.mode = rand() % 2 ? MODE_ALTSCREEN : 0;
	term.c.y = rand() % term.row;
	for (int i = 0; i < term.row; i++) { term.line[i] = fresh(); term.alt[i] = fresh(); }
	for (int i = 0; i < term.histn; i++) term.hist[(term.histi - i + HISTSIZE) % HISTSIZE] = fresh();
	persist_set_cwd("/tmp/some where");
	persist_set_altcmd("nvim 'a b'");
	persist_set_ephemeral(rand() % 2);
	persist_init(getpid());
	persist_save();
	printf("%s\n", persistdir);
	int cmd = persist_ephemeral || term.mode & MODE_ALTSCREEN;
	fprintf(f, "%d %d %d %d %d %d %d\n", term.col, term.row, term.histn, term.c.y, persist_ephemeral, 15, cmd ? 10 : 0);
	for (int i = term.histn - 1; i >= 0; i--) line(f, term.hist[(term.histi - i + HISTSIZE) % HISTSIZE]);
	for (int i = 0; i < term.row; i++) line(f, term.mode & MODE_ALTSCREEN ? term.alt[i] : term.line[i]);
	return 0;
}
