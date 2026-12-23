/* The characters the C st draws on macOS, as CoreText gives them, for the
 * test's own font.cbang (see fontdump.c). No window. In a checkout of st:
 * cc -fobjc-arc -I. macdump.m $(FRAMEWORKS) -o macdump; macdump RUNES_FILE OUT [SIZE_IN_POINTS] */
#include "macos/renderer.m"
static void put(FILE *o, int v) { fwrite(&v, 4, 1, o); }
int main(int argc, char **argv) {
	@autoreleasepool {
		id<MTLDevice> d = MTLCreateSystemDefaultDevice();
		MTKView *v = [[MTKView alloc] initWithFrame:NSMakeRect(0, 0, 64, 64) device:d];
		int runes[4096], n = 0; FILE *f = fopen(argv[1], "r");
		while (n < 4096 && fscanf(f, "%d", runes + n) == 1) n++;
		if (!mac_renderer_init((__bridge void *)v, "SFMono-Regular:size=11", argc > 3 ? atof(argv[3]) : 11)) return 1;
		mac_renderer_set_scale(2.0);
		FILE *o = fopen(argv[2], "wb");
		double m[8] = {r.ascent * 2, r.descent * 2, r.leading * 2, r.cellWidth * 2, r.cellHeight * 2};
		fwrite(m, 8, 8, o); put(o, n * 8);
		printf("ascent %g descent %g leading %g cell %g x %g\n", m[0], m[1], m[2], m[3], m[4]);
		for (int s = 0; s < 8; s++) for (int i = 0; i < n; i++) {
			RuneGlyphs c = {0};
			layoutRune(0, runes[i], (s & 1 ? MAC_FONT_ITALIC : 0) | (s & 2 ? MAC_FONT_BOLD : 0) | (s & 4 ? MAC_FONT_EMOJI : 0), 0, 0, 0, 0, 0, (MacColor){0}, &c);
			put(o, runes[i]); put(o, s); put(o, c.count);
			for (int k = 0; k < c.count; k++) {
				GlyphMetrics *g = &c.glyph[k]; int w = g->width, h = g->height;
				double q[6] = {c.x[k], c.y[k], g->left, g->top, g->inkWidth, g->inkHeight};
				fwrite(q, 8, 6, o); put(o, w); put(o, h); put(o, g->colorGlyph);
				if (!w || !h) continue;
				unsigned char *p = malloc(w * h * 4);
				[r.atlas getBytes:p bytesPerRow:w * 4 fromRegion:MTLRegionMake2D((int)lrintf(g->u0 * ATLAS_SIZE), (int)lrintf(g->v0 * ATLAS_SIZE), w, h) mipmapLevel:0];
				fwrite(p, 4, w * h, o); free(p);
			}
		}
		fclose(o);
	}
	return 0;
}
