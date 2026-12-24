/* Which font fontconfig gives for characters, asked as the C st asks it
 * (gpufallbackface in render/gpu.c). A line each: style, character, font. */
#include <fontconfig/fontconfig.h>
#include <stdio.h>

int main(void) {
    static const int keys[] = { 0, 1, 2, 3, 4 };        /* +1 italic, +2 bold, +4 a colour picture */
    FcInit();
    for (int k = 0; k < 5; k++) {
        int key = keys[k];
        for (int u = 33; u < 0x30000; u++) {
            int emoji = (u >= 0x2300 && u < 0x2c00) || (u >= 0x1f000 && u < 0x1fb00);
            if ((u >= 0xd800 && u < 0xe000) || u % (emoji && !(key & 3) ? 1 : 41)) continue;
            FcPattern *p = FcPatternCreate(); FcCharSet *c = FcCharSetCreate(); FcResult r; FcChar8 *file = (FcChar8 *)"none"; int index = 0;
            FcCharSetAddChar(c, u);
            FcPatternAddCharSet(p, FC_CHARSET, c);
            FcPatternAddBool(p, FC_SCALABLE, 1);
            FcPatternAddBool(p, FC_COLOR, (key & 4) != 0);
            if (key & 2) FcPatternAddInteger(p, FC_WEIGHT, FC_WEIGHT_BOLD);
            if (key & 1) FcPatternAddInteger(p, FC_SLANT, FC_SLANT_ITALIC);
            FcConfigSubstitute(NULL, p, FcMatchPattern);
            FcDefaultSubstitute(p);
            FcPattern *m = FcFontMatch(NULL, p, &r);
            if (m) { FcPatternGetString(m, FC_FILE, 0, &file); FcPatternGetInteger(m, FC_INDEX, 0, &index); }
            printf("%d %d %s %d\n", key, u, file, index);
            if (m) FcPatternDestroy(m);
            FcCharSetDestroy(c); FcPatternDestroy(p);
        }
    }
    return 0;
}
