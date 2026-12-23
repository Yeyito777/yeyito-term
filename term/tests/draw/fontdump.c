/* The characters the C st draws, exactly as render/gpu.c gets them from
 * FreeType, for the test's own font.cbang. fontdump NAME PX RUNES_FILE OUT [PX_OF_THE_CELL] */
#include <ft2build.h>
#include FT_FREETYPE_H
#include <fontconfig/fontconfig.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static FT_Library ft;
static FT_Face openpat(FcPattern *p) {
	FcResult r; FcChar8 *file; int index = 0; FT_Face f;
	FcConfigSubstitute(NULL, p, FcMatchPattern); FcDefaultSubstitute(p);
	FcPattern *m = FcFontMatch(NULL, p, &r);
	FcPatternGetString(m, FC_FILE, 0, &file); FcPatternGetInteger(m, FC_INDEX, 0, &index);
	return FT_New_Face(ft, (char *)file, index, &f) ? NULL : f;
}
static void size(FT_Face f, int color, int px) {
	if (color && f->num_fixed_sizes > 0) FT_Select_Size(f, 0); else FT_Set_Pixel_Sizes(f, 0, px);
}
static FT_Face fallback(int rune, int style, int color, int px) {
	FcPattern *p = FcPatternCreate(); FcCharSet *c = FcCharSetCreate();
	FcCharSetAddChar(c, rune); FcPatternAddCharSet(p, FC_CHARSET, c);
	FcPatternAddBool(p, FC_SCALABLE, 1); FcPatternAddBool(p, FC_COLOR, color);
	if (style & 2) FcPatternAddInteger(p, FC_WEIGHT, FC_WEIGHT_BOLD);
	if (style & 1) FcPatternAddInteger(p, FC_SLANT, FC_SLANT_ITALIC);
	FT_Face f = openpat(p); if (f) size(f, color, px); return f;
}
static void put(FILE *o, int v) { fwrite(&v, 4, 1, o); }
int main(int argc, char **argv) {
	int px = atoi(argv[2]), n = 0, runes[4096], at;
	FILE *in = fopen(argv[3], "r"), *o = fopen(argv[4], "wb");
	FT_Face face[4];
	FT_Init_FreeType(&ft);
	while (n < 4096 && fscanf(in, "%d", &runes[n]) == 1) n++;
	for (int s = 0; s < 4; s++) {
		FcPattern *p = FcNameParse((FcChar8 *)argv[1]);
		if (s & 1) FcPatternAddInteger(p, FC_SLANT, FC_SLANT_ITALIC);
		if (s & 2) FcPatternAddInteger(p, FC_WEIGHT, FC_WEIGHT_BOLD);
		face[s] = openpat(p); size(face[s], 0, px);
	}
	int adv = 0;
	for (int c = 32; c < 127; c++) { FT_Load_Char(face[0], c, FT_LOAD_DEFAULT); adv += (face[0]->glyph->advance.x + 32) >> 6; }
	put(o, n * 4); put(o, px); put(o, face[0]->size->metrics.ascender >> 6); put(o, -(face[0]->size->metrics.descender >> 6)); put(o, (adv + 94) / 95);
	int base = argc > 5 ? atoi(argv[5]) : px; adv = 0;
	size(face[0], 0, base);
	for (int c = 32; c < 127; c++) { FT_Load_Char(face[0], c, FT_LOAD_DEFAULT); adv += (face[0]->glyph->advance.x + 32) >> 6; }
	put(o, face[0]->size->metrics.ascender >> 6); put(o, -(face[0]->size->metrics.descender >> 6)); put(o, (adv + 94) / 95);
	size(face[0], 0, px);
	unsigned char *data = calloc(1, 64 << 20); at = 0;
	for (int s = 0; s < 4; s++) for (int i = 0; i < n; i++) {
		int r = runes[i], want = (r >= 0x1f000 && r <= 0x1faff) || (r >= 0x2600 && r <= 0x27bf);
		FT_Face f = face[s], b;
		if (want && (b = fallback(r, s, 1, px))) f = b;
		if (!FT_Get_Char_Index(f, r) && (b = fallback(r, s, 0, px))) f = b;
		if (FT_Load_Char(f, r, FT_LOAD_RENDER | (want ? FT_LOAD_COLOR : FT_LOAD_TARGET_NORMAL)))
			{ f = face[0]; FT_Load_Char(f, 0xfffd, FT_LOAD_RENDER); }
		FT_Bitmap *m = &f->glyph->bitmap; int col = m->pixel_mode == FT_PIXEL_MODE_BGRA;
		put(o, r | s << 21); put(o, m->width); put(o, m->rows); put(o, f->glyph->bitmap_left); put(o, f->glyph->bitmap_top); put(o, col); put(o, at); put(o, f->glyph->advance.x >> 6);
		for (unsigned y = 0; y < m->rows; y++) for (unsigned x = 0; x < m->width; x++) {
			unsigned char *q = m->buffer + y * m->pitch;
			if (col) { data[at++] = q[x*4+2]; data[at++] = q[x*4+1]; data[at++] = q[x*4]; data[at++] = q[x*4+3]; }
			else data[at++] = m->pixel_mode == FT_PIXEL_MODE_MONO ? ((q[x >> 3] & (0x80 >> (x & 7))) ? 255 : 0) : q[x];
		}
	}
	fwrite(data, 1, at, o); fclose(o);
	return 0;
}
