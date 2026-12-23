/* The operations of gfx_cases.py done by the C st's graphics.c, and what came
 * of each printed; gfx_test.cbang prints the same. */
#include "../../../graphics.c"

#define ROWS 12
static Glyph cells[1000];
static int row_line[ROWS], hist[64], histn, scr, altnow;
static unsigned char *file, *at;

static int num(void) { int v; memcpy(&v, at, 4); at += 4; return v; }
static Line lineof(int i) { return &cells[i]; }
static int idof(Line l) { return (int)(l - cells); }

static int rowof(Line l, int alt) {
	int i, id = idof(l);
	if (alt != altnow) return INT_MIN;
	for (i = 0; !alt && i < histn; i++)
		if (hist[i] == id) return i - (histn - scr);
	for (i = 0; i < ROWS; i++)
		if (row_line[i] == id) return alt ? i : i + scr;
	return INT_MIN;
}

static Line reflow_at(void *c, long long i) {
	(void)c;
	return i >= 5 && i < 5 + ROWS ? lineof(row_line[i - 5]) : NULL;
}

static int hash(uint64_t serial) {
	GraphicsImage *im;
	const unsigned char *p;
	unsigned h = 0;
	int had;
	size_t i, n;
	for (im = images; im && im->serial != serial; im = im->next);
	had = im->rgba != NULL;
	if (!(p = graphics_image_pixels(serial))) return -1;
	n = (size_t)im->width * im->height;
	for (i = 0; i < n; i += 1 + n / 100000)
		h = h * 31 + ((unsigned)p[4*i+3] << 24 | p[4*i] << 16 | p[4*i+1] << 8 | p[4*i+2]);
	if (!had) graphics_release_image_pixels(serial);
	return (int)h;
}

static void show(const GraphicsPlacementView *v, void *c) {
	(void)c;
	printf("  %d %d %d size %d %d src %d %d %d %d line %d col %d row %d alt %d cells %d %d off %d %d nat %d z %d sel %d text %d px %d\n",
	    (int)v->serial, (int)v->image_id, (int)v->placement_id, v->image_width, v->image_height,
	    v->source_x, v->source_y, v->source_width, v->source_height, idof(v->anchor), v->column, v->row, v->alt,
	    v->columns, v->rows, v->pixel_x, v->pixel_y, v->natural_size, v->z, v->selected, v->text != NULL, hash(v->serial));
}

static int sel[4];
static int is_selected(int x, int y, int w, int h, void *c) {
	(void)c;
	return x < sel[0] + sel[2] && x + w > sel[0] && y < sel[1] + sel[3] && y + h > sel[1];
}

int main(int argc, char **argv) {
	FILE *f = fopen(argv[1], "rb");
	long size;
	int i, n = 0, a, b, c, d;
	fseek(f, 0, SEEK_END); size = ftell(f); rewind(f);
	at = file = malloc(size);
	if (fread(file, 1, size, f) != (size_t)size) return 1;
	for (;; n++) {
		int kind = *at++;
		switch (kind) {
		case '.': return 0;
		case 'T':
			altnow = num(); scr = num(); histn = num();
			for (i = 0; i < ROWS; i++) row_line[i] = num();
			for (i = 0; i < histn; i++) hist[i] = num();
			break;
		case 'R': graphics_recycle_line(lineof(num())); break;
		case 'M': a = num(); b = num(); graphics_reanchor_line(lineof(a), lineof(b)); break;
		case 'D': a = num(); b = num(); c = num(); graphics_detach_line(lineof(a), lineof(b), c); break;
		case 'F': a = num(); b = num(); c = num(); d = num(); graphics_reflow_line(lineof(a), b, c, d, reflow_at, NULL); break;
		case 'C': graphics_clear_buffer(num()); break;
		case 'E': printf("%d extent %d\n", n, graphics_line_extent(lineof(num()))); break;
		case 'X': graphics_compact_images(); break;
		case 'Z': graphics_reset(); break;
		case 'B': a = num(); at += a; break;
		case 'A': {
			GraphicsCommandResult r;
			int anchor = num(), column = num(), alt = num(), cw = num(), ch = num(), rows = num(), avail = num();
			num();
			a = num();
			graphics_handle_apc((char *)at, a, lineof(anchor), column, alt, cw, ch, rows, rowof, avail, &r);
			at += a;
			r.response[r.response_len] = 0;
			for (i = 0; r.response[i]; i++) if (r.response[i] == 27) r.response[i] = '^';
			printf("%d apc %d %d %d %d %d %s\n", n, r.redraw, r.move_cursor, r.columns, r.rows, (int)r.response_len, r.response);
			break;
		}
		case 'S': {
			unsigned char *png, *px;
			size_t size;
			unsigned h = 0;
			for (i = 0; i < 4; i++) sel[i] = num();
			if (!graphics_selection_png(altnow, rowof, is_selected, NULL, &png, &size)) { printf("%d copy 0\n", n); break; }
			px = stbi_load_from_memory(png, (int)size, &a, &b, &c, 4);
			for (i = 0; i < a * b; i += 1 + a * b / 100000) h = h * 31 + ((unsigned)px[4*i+3] << 24 | px[4*i] << 16 | px[4*i+1] << 8 | px[4*i+2]);
			printf("%d copy %d %d %d\n", n, a, b, (int)h);
			if (getenv("SIZES")) fprintf(stderr, "%d %d x %d: %d\n", n, a, b, (int)size);
			free(png); stbi_image_free(px);
			break;
		}
		case 'V': {
			GraphicsTextObject o[1024];
			int first = num(), end = num();
			printf("%d images %d places %d bytes %d\n", n, (int)image_count, (int)placement_count, (int)total_image_bytes);
			for (i = 0; i < 3; i++) graphics_draw_rows(altnow, i, 10, 20, first, end, rowof, show, NULL);
			a = (int)graphics_text_objects(altnow, rowof, o, 1024);
			for (i = 0; i < a; i++) {
				unsigned h = 0;
				const char *p;
				for (p = o[i].text; *p; p++) h = h * 31 + (unsigned char)*p;
				printf("  text %d %d %d %d : %d %d\n", o[i].column, o[i].row, o[i].columns, o[i].rows, (int)strlen(o[i].text), (int)h);
			}
			for (a = 0, i = 0; i < ROWS; i++) a = a * 2 + graphics_row_has_text_object(altnow, i, rowof);
			printf("  seen %d rows %d\n", graphics_has_visible_placements(altnow, ROWS, rowof), a);
			break;
		}
		default: printf("what is %d\n", kind); return 1;
		}
	}
}
