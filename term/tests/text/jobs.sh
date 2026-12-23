# What run.sh compares: look (n: cells, c: cells, colour, l: Xft), font, face index, pixel sizes.
T=/usr/share/fonts/TTF
job n $T/JetBrainsMono-Regular.ttf 0 8 12 14 18 28
job n $T/JetBrainsMono-Bold.ttf 0 14 28
job n $T/JetBrainsMono-Italic.ttf 0 14 28
job n $T/JetBrainsMono-BoldItalic.ttf 0 14 28
job n /usr/share/fonts/Adwaita/AdwaitaMono-Regular.ttf 0 14
job n $T/DejaVuSans.ttf 0 14 23
job c /usr/share/fonts/twemoji/twemoji.ttf 0 14
N=/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc
part n $N 0 14 0 1500
part n $N 0 14 9400 10400
part n $N 0 24 30000 31000
part n $N 0 18 60000 61000
job n /usr/share/fonts/gsfonts/NimbusSans-Regular.otf 0 14 28
job n /usr/share/fonts/gsfonts/D050000L.otf 0 14 28
# FreeType's own hinter: for fonts without programs, and for Xft's look, whose
# numbers are characters. Left out: ª and №, which it files under a script by
# the font's table of substitutions (GSUB), which is not read here.
job n $T/DejaVuMathTeXGyre.ttf 0 14
for px in 13 14 18; do
    part l $T/JetBrainsMono-Regular.ttf 0 $px 0 170
    part l $T/JetBrainsMono-Regular.ttf 0 $px 171 8470
    part l $T/JetBrainsMono-Regular.ttf 0 $px 8471 65536
done
part l $T/JetBrainsMono-Bold.ttf 0 14 171 8470
part l $T/JetBrainsMono-Italic.ttf 0 16 171 8470
part l $T/DejaVuSans.ttf 0 14 0 8448
part l /usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf 0 23 0 8448
part l $N 0 14 19968 20468
part l $N 0 24 12288 12544
