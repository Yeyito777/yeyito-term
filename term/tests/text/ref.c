/* What FreeType makes of glyphs, as the C st asks for them: the reference for
 * the C! code.
 *   ref JOBS > OUT          one line per glyph: glyph width height left top advance hash
 *   ref JOBS JOB GLYPH      that one glyph as numbers
 * A line of JOBS: PATH INDEX SIZE(26.6) LOOK FROM TO, LOOK n (cells),
 * c (cells, colour) or l (Xft); FROM and TO are characters for l, glyphs for
 * the others. */
#include <ft2build.h>
#include FT_FREETYPE_H
#include <stdio.h>
#include <stdlib.h>
int main(int argc, char **argv) {
    FT_Library lib; FT_Init_FreeType(&lib);
    FILE *in = fopen(argv[1], "r"); char path[600], look; int index, size, from, to, job = 0;
    int only = argc > 2 ? atoi(argv[2]) : -1;
    while (fscanf(in, "%599s %d %d %c %d %d", path, &index, &size, &look, &from, &to) == 6) {
        if (only >= 0 && job != only) { job++; continue; }
        FT_Face f;
        if (FT_New_Face(lib, path, index, &f)) { fprintf(stderr, "no %s\n", path); return 1; }
        if (FT_IS_SCALABLE(f)) FT_Set_Char_Size(f, size, size, 0, 0); else FT_Select_Size(f, 0);
        if (look == 'n') FT_Set_Pixel_Sizes(f, 0, size >> 6);
        int flags = look == 'c' ? FT_LOAD_COLOR : look == 'n' ? FT_LOAD_TARGET_NORMAL : FT_LOAD_TARGET_LIGHT | FT_LOAD_FORCE_AUTOHINT;
        if (only < 0) printf("job %d\n", job);
        if (look != 'l' && to > f->num_glyphs) to = f->num_glyphs;
        if (argc > 3) { from = atoi(argv[3]); to = from + 1; }
        for (int at = from; at < to; at++) {
            int g = look == 'l' ? (int)FT_Get_Char_Index(f, at) : at;
            if (look == 'l' && !g) continue;
            if (look == 'l') printf("%x ", at);
            if (FT_Load_Glyph(f, g, flags)) { printf("%d fails\n", g); continue; }
            if (argc > 3 && f->glyph->format == FT_GLYPH_FORMAT_OUTLINE) {
                FT_Outline *o = &f->glyph->outline;
                for (int i = 0; i < o->n_points; i++) printf("%d: %ld %ld %d\n", i, o->points[i].x, o->points[i].y, o->tags[i] & 3);
            }
            if (FT_Render_Glyph(f->glyph, look != 'l' ? FT_RENDER_MODE_NORMAL : FT_RENDER_MODE_LIGHT)) { printf("%d fails\n", g); continue; }
            FT_Bitmap *b = &f->glyph->bitmap; unsigned h = 2166136261u;
            int color = b->pixel_mode == FT_PIXEL_MODE_BGRA;
            static const int rgba[4] = { 2, 0, -2, 0 };
            for (unsigned y = 0; y < b->rows; y++) for (unsigned x = 0; x < b->width * (color ? 4 : 1); x++) h = (h ^ b->buffer[(int)y * b->pitch + (int)x + (color ? rgba[x & 3] : 0)]) * 16777619u;
            printf("%d %u %u %d %d %ld %d\n", g, b->width, b->rows, b->rows && b->width ? f->glyph->bitmap_left : 0, b->rows && b->width ? f->glyph->bitmap_top : 0, f->glyph->advance.x >> 6, (int)h);
            if (argc > 3) for (unsigned y = 0; y < b->rows; y++) { for (unsigned x = 0; x < b->width; x++) printf("%4d", b->buffer[y * b->pitch + x]); printf("\n"); }
        }
        FT_Done_Face(f); job++;
    }
    return 0;
}
