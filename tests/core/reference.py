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
       "int pinned = copyhist && !IS_SET(MODE_ALTSCREEN) && term.scr > 0 && term.scr < term.histn;\n"
       "\tif (pinned) { term.scr++; if (vimnav.mode >= 2) vimnav.anchor_abs_y--; }")

# In both output paths it is the destination after wrapping that can
# overwrite the selection, including the second cell of a wide character.
change("if (selected(term.c.x, term.c.y))\n\t\tselclear();", "")
# Check before moving cells in insert mode, while the row has its old length.
insert = "IS_SET(MODE_INSERT) && term.c.x+width < term.col"
shift = src[src.index("if (" + insert + ") {"):src.index("if (term.c.x+width > term.col) {")]
change(shift, "int inserting = " + insert + ";\n\t")
change("tsetchar(u, &term.c.attr, term.c.x, term.c.y);",
       "if (selected(term.c.x, term.c.y + term.scr) ||\n"
       "\t    (width == 2 && term.c.x + 1 < term.col && selected(term.c.x + 1, term.c.y + term.scr)))\n"
       "\t\tselclear();\n"
       "\t" + shift.replace(insert, "inserting") + "tsetchar(u, &term.c.attr, term.c.x, term.c.y);")
change("if (sel.ob.x != -1 && selected(term.c.x, term.c.y))\n\t\tselclear();", "")
change("if (gp->mode & ATTR_WIDE) {",
       "if (sel.ob.x != -1 && selected(term.c.x, term.c.y + term.scr)) selclear();\n"
       "\tif (gp->mode & ATTR_WIDE) {")

# A pending click or a selection on the other screen has no text here.
change("if (sel.ob.x == -1)\n\t\treturn NULL;", "if (!selection_active())\n\t\treturn NULL;")

# Keep the last visible extent if the screen changes during a drag.
change("oldey = sel.oe.y;",
       "if (sel.alt != IS_SET(MODE_ALTSCREEN)) {\n"
       "\t\tif (done) sel.mode = SEL_IDLE;\n"
       "\t\treturn;\n"
       "\t}\n\toldey = sel.oe.y;")

# The second cell of a wide character is on the word side of a space.
change("if (!(gp->mode & ATTR_WDUMMY) && (delim != prevdelim", "if ((delim != prevdelim")

# Live rows are offset in the view. The recycled row has already left it.
change("if (selected(x, y))", "if (selected(x, y + term.scr))")
change("tclearregion(0, orig, term.col-1, orig+n-1);",
       "int saved = sel.ob.x;\n"
       "\tif (pinned) sel.ob.x = -1;\n"
       "\ttclearregion(0, orig, term.col-1, orig+n-1);\n"
       "\tif (pinned) sel.ob.x = saved;")

# History scrolls the whole view. Line edits move a region in view coordinates.
change("static void selscroll(int, int);", "static void selscroll(int, int, int);")
# An alternate screen starts at its own first row. Input and explicit
# scrolling replace the saved shell view, also for its hidden selection.
change("void\ntreset(void)\n{", "static int shellscr;\nvoid\ntreset(void)\n{\n\tshellscr = 0;")
change("if (set ^ alt) /* set is always 1 or 0 */\n\t\t\t\t\ttswapscreen();",
       "if (set ^ alt) {\n"
       "\t\t\t\t\tif (set) { shellscr = term.scr; term.scr = 0; }\n"
       "\t\t\t\t\telse if (shellscr) { term.scr = shellscr; shellscr = 0; }\n"
       "\t\t\t\t\ttswapscreen();\n\t\t\t\t}")
change("if (term.scr > 0) {\n\t\tterm.scr -= n;",
       "if (term.scr > 0 || shellscr) {\n\t\tterm.scr -= n;")
view = "void\nkscrolldown(const Arg* a)"
change(view, """static void
selmove(int n)
{
    if (sel.nb.y + n < 0 || sel.ne.y + n >= term.row) {
        selclear();
        return;
    }
    sel.ob.y += n; sel.oe.y += n;
    sel.nb.y += n; sel.ne.y += n;
    if (vimnav.mode >= 2 && sel.alt == IS_SET(MODE_ALTSCREEN)) {
        vimnav.anchor_abs_y += n;
        vimnav.y += n;
    }
}

static void
selviewscroll(int n)
{
    if (!sel.alt) n -= shellscr;
    shellscr = 0;
    if (!n || sel.ob.x == -1) return;
    if (sel.alt || !IS_SET(MODE_ALTSCREEN)) {
        selscroll(0, term.row - 1, n);
    } else selmove(n);
}

""" + view)
for delta in ("n", "-n"):
    change(f"selscroll(0, {delta});", f"selviewscroll({delta});")

# While pinned, the first row moves above the header and the footer moves
# down. Reverse index replaces the two newest history rows.
change("if (hadgraphics)\n\t\ttfulldirt();",
       "if (hadgraphics || (term.scr && (orig || term.bot < term.row - 1)))\n\t\ttfulldirt();", 2)
change("if (term.scr == 0)\n\t\tselscroll(orig, n);", """
    if (copyhist && !IS_SET(MODE_ALTSCREEN) && term.scr && sel.ob.x != -1 && !sel.alt && sel.nb.y < term.scr) {
        if (sel.ne.y >= term.scr - 2) selclear();
        else selmove(1);
    } else selscroll(orig + term.scr, MIN(term.bot + term.scr, term.row - 1), n);""")
change("if (term.scr == 0)\n\t\tselscroll(orig, -n);", """
    if (!copyhist || IS_SET(MODE_ALTSCREEN) || !term.scr)
        selscroll(orig + term.scr, MIN(term.bot + term.scr, term.row - 1), -n);
    else if (!pinned) { if (sel.ob.x != -1 && !sel.alt) selmove(-1); }
    else if (sel.ob.x != -1 && !sel.alt && (orig || term.bot < term.row - 1)) {
        int first = term.scr - 1, top = first + orig, bottom = first + term.bot;
        if (sel.ne.y > bottom) {
            if (sel.nb.y <= bottom) selclear(); else selmove(1);
        } else if (orig && sel.ne.y >= first && sel.nb.y <= top) {
            if (sel.nb.y == top && sel.ne.y == top) selmove(-orig);
            else if (sel.nb.y >= first && sel.ne.y < top) selmove(1);
            else selclear();
        }
    }""")
scroll = src[src.index("selscroll(int orig, int n)"):src.index("\nvoid\ntnewline(")]
change(scroll, scroll.replace("int orig, int n", "int orig, int bot, int n")
       .replace("term.top", "orig").replace("term.bot", "bot"))

# The alternate screen slides live rows in both grids on a shrink.
slide = "for (i = 0; i <= term.c.y - row; i++) {"
change(slide, """if (sel.ob.x != -1) {
        int gone = MAX(term.c.y - row + 1, 0);
        int scr = !sel.alt && shellscr ? shellscr : term.scr;
        if (gone && sel.ne.y >= scr) {
            if (sel.nb.y < scr + gone) selclear();
            else selmove(-gone);
        }
        if (sel.ne.y >= row || sel.ne.x >= tmp || sel.ob.x >= tmp || sel.oe.x >= tmp) selclear();
    }
    """ + slide)

# Spaces at a soft wrap are inside the copied text, except on blank rows.
change("while (last >= gp && last->u == ' ')",
       "if (sel.type == SEL_REGULAR && y < sel.ne.y && (TLINE(y)[term.col - 1].mode & ATTR_WRAP)) {\n"
       "\t\t\t\twhile (last >= TLINE(y) && last->u == ' ') --last;\n"
       "\t\t\t\tif (last >= TLINE(y)) last = &TLINE(y)[term.col - 1];\n"
       "\t\t\t} else while (last >= gp && last->u == ' ')")

# The same applies on rows containing an image with selection text.
trim = "while (ptr > textend && ptr[-1] == ' ')"
change(trim, "char *untrimmed = ptr;\n\t\t" + trim)
empty = "if (ptr == rowstart)\n\t\t\tcontinue;"
change(empty, empty + "\n\t\tif (sel.type == SEL_REGULAR && y < sel.ne.y && "
       "(TLINE(y)[term.col - 1].mode & ATTR_WRAP)) ptr = untrimmed;")

# The rightmost cell marks a wrap even if the cursor is on the leading half.
change("gp->mode |= ATTR_WRAP;\n\t\ttnewline(1);",
       "gp[term.c.x == term.col - 2 && (gp->mode & ATTR_WIDE)].mode |= ATTR_WRAP;\n\t\ttnewline(1);", 2)
# A blank skipped before a wide glyph is layout, on output as on resize.
change("if (term.c.x+width > term.col) {", """if (term.c.x+width > term.col) {
        if (IS_SET(MODE_WRAP) && term.col > 1 && gp->u == ' ' && !(gp->mode & ATTR_WRAP))
            gp->mode |= ATTR_WRAP | 16384;""")
for cell in ("prevgp", "gp"):
    change(f"ISDELIM({cell}->u)", f"(!({cell}->mode & 16384) && ISDELIM({cell}->u))")
change("if (gp->mode & ATTR_WDUMMY)\n\t\t\t\t\tcontinue;",
       "if (gp->mode & (ATTR_WDUMMY | 16384))\n\t\t\t\t\tcontinue;")
change("if (!(gp->mode & ATTR_WDUMMY) && x <= lastx)", "if (!(gp->mode & (ATTR_WDUMMY | 16384)) && x <= lastx)")

# Count actual output rows when the C reflow leaves gaps before wide glyphs.
change("\t\trfpush(rf, line);\n\t}\n\n\tif (cursor_in_line) {\n"
       "\t\t*cursor_abs = first + cursor_off / newcol;\n"
       "\t\t*cursor_x = cursor_off % newcol;\n\t}",
       "\t\tif (cursor_in_line && off <= cursor_off && cursor_off < off + n) {\n"
       "\t\t\t*cursor_abs = rf->total;\n\t\t\t*cursor_x = cursor_off - off;\n"
       "\t\t}\n\t\trfpush(rf, line);\n\t}")

# The padding cell before a wide character belongs to this width alone.
change("line[i].mode &= ~ATTR_WRAP;", "line[i].mode &= ~(ATTR_WRAP | 16384);")
change("line[newcol - 1].mode |= ATTR_WRAP;",
       "line[newcol - 1].mode |= ATTR_WRAP | (n < newcol ? 16384 : 0);")
for row in ("oldhist[idx]", "oldline[y]"):
    change(f"append_len = wrapped ? oldcol : linelenwidth({row}, oldcol);",
           f"append_len = wrapped ? oldcol - !!({row}[oldcol - 1].mode & 16384) : linelenwidth({row}, oldcol);")

# A pending wrap denotes the position after the last glyph, even on resize.
change("\ttmoveto(term.c.x, term.c.y);\n\tLIMIT(term.ocx, 0, newcol - 1);",
       "\tint pending = (c.state & CURSOR_WRAPNEXT) && term.c.y >= 0;\n"
       "\ttmoveto(term.c.x, term.c.y);\n"
       "\tif (pending) {\n"
       "\t\tint next = term.c.x + ((term.line[term.c.y][term.c.x].mode & ATTR_WIDE) ? 2 : 1);\n"
       "\t\tif (next < newcol) term.c.x = next; else term.c.state |= CURSOR_WRAPNEXT;\n"
       "\t}\n\tLIMIT(term.ocx, 0, newcol - 1);")

Path(sys.argv[1]).write_text(src)
