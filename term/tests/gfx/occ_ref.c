/* The frames of occ_cases.py drawn over by the C st's image_occlusion.c. */
#include "../../../render/image_occlusion.c"
#include <stdio.h>
#include <string.h>
static Glyph grid[60][40];
static int view[12];
static unsigned char *at;
static int num(void) { int v; memcpy(&v, at, 4); at += 4; return v; }
static Line line_at(int y) { return view[y] < 0 ? NULL : grid[view[y]]; }
static void drew(Glyph g, int x, int y, void *c) { printf(" %d %d %d %d %d %d\n", x, y, (int)g.u, (int)g.mode, (int)g.fg, (int)g.bg); }
int main(int argc, char **argv) {
	static ImageOcclusion s;
	FILE *f = fopen(argv[1], "rb");
	long size, extra = 0;
	int i, n = 0, a, b;
	fseek(f, 0, SEEK_END); size = ftell(f); rewind(f);
	at = malloc(size);
	if (fread(at, 1, size, f) != (size_t)size) return 1;
	for (;;) switch (*at++) {
	case '.': return 0;
	case 'G': { Glyph g = {0}; a = num(); b = num(); g.u = num(); g.mode = num(); g.fg = num(); g.bg = num(); grid[a][b] = g; break; }
	case 'V': for (i = 0; i < 12; i++) view[i] = num(); break;
	case 'N': s.cells -= extra; extra = num(); s.cells += extra; break;
	case 'Z': image_occlusion_clear(&s); break;
	case 'F': {
		ImageOcclusionClip c;
		int on = num(), cols, k;
		c.top = num(); c.end = num(); c.left = num(); c.right = num(); cols = num(); k = num();
		image_occlusion_begin(&s);
		for (i = 0; i < k; i++) {
			GraphicsPlacementView p = {0};
			p.serial = num(); p.image_id = num(); p.placement_id = num(); p.column = num(); p.row = num();
			p.columns = num(); p.rows = num(); p.z = num(); p.natural_size = num(); p.pixel_x = num();
			a = num();
			image_occlusion_draw_clipped(&s, &p, cols, 12, line_at, a ? drew : NULL, NULL, on ? &c : NULL);
		}
		image_occlusion_end(&s);
		printf("%d cells %d\n", n++, (int)s.cells);
	}
	}
}
