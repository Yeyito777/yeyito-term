"""Make a temporary st.c for differential tests. The archive stays as it was.

Only the intentional differences in DESIGN.md exercised by these scripts
belong here. Check those separately against fixed expectations in grid.cbang.
"""
from pathlib import Path
import sys

src = (Path(__file__).resolve().parents[2] / "c/st.c").read_text()


def change(old, new, count=1):
    global src
    if src.count(old) != count:
        raise SystemExit(f"unexpected st.c around {old!r}")
    src = src.replace(old, new)


# Alternate screen scrolling cannot add to or overwrite the normal history.
change("if (copyhist) {", "if (copyhist && !IS_SET(MODE_ALTSCREEN)) {", 2)
# Preserve the same history row at the top when the live grid changes.
change("if (term.scr > 0 && term.scr < HISTSIZE)\n"
       "\t\tterm.scr = MIN(term.scr + n, MIN(term.histn, HISTSIZE-1));",
       "if (copyhist && !IS_SET(MODE_ALTSCREEN) && term.scr > 0 && term.scr < term.histn)\n"
       "\t\tterm.scr++;")

Path(sys.argv[1]).write_text(src)
