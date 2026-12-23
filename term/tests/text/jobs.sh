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
