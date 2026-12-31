# How st is made

st is written in the C! language: `changeable/` is the whole program. Until
December 2026 it was a C program, which is kept in `c/`. That one is the
reference: same behaviour, same look, same escape sequences, same speed or
better, but for what is listed below, and the tests build it to compare.

## Installing

    ./install.sh             install or update; open windows change to the new code and keep their programs
    ./install.sh --back      put back the st that was there before
    ./install.sh --try DIR   install below DIR, and touch nothing else

Build with cbang from `bbd875d` or later (`CBANG` names one). Live updates
work on level 31 or later. What it starts is

    cbang --many --spare --bare --hidden --allow pty,clipboard,files --class st-256color,st-256color term --

`--hidden` is needed: without it the window is on the screen before the terminal
has said its size and hints, so `-i` does not float. `--spare` keeps one
started ahead, so the next window opens at once.

On Linux, `ST_WARM_ZSH=1 ./install.sh` also starts zsh in the waiting
window. This choice persists across installs. `ST_WARM_ZSH=0 ./install.sh`
turns it off. It requires libcrypto and a zsh setup that can run early,
before the final window size is known, even when that shell goes unused.
One extra shell waits, with its output held in its own pty.

Only a plain launch in the installing user's home can take it. Every argument
(including `-e` and `--from-save`) takes the normal path. In
`app/warm.cbang`, a short-lived helper checks the environment, working
directory, umask and file metadata both before starting the shell and when
taking it. A mismatch, failed check or dead shell means a fresh start.
`scripts/st-zsh-check.c` lists the default paths, including `.zshhistory`.
Add other startup dependencies to `~/.config/st/zsh-inputs`, one absolute
or home-relative path per line. The helper only stats these files.
`python3 tests/whole/warm.py` checks reuse and fallback on real ptys.

`install.sh` changes every open terminal at once and none loses its
shell. C! itself: `~/Workspace/active-development/cbang` (LANGUAGE.md first,
then COLLECTIONS.md, GPU.md, LIVE.md).

A change that needs a migration has `changeable/migrate.cbang` in its commit, is
installed from that commit, and the next commit takes the file out again (to
`tests/whole/migrations/` if worth keeping). It must do nothing in a terminal
that already has the new layout: each apply runs it as long as it is there.

## Parts

| Directory | What | In the C |
|---|---|---|
| `changeable/schema.cbang` | the memory all parts share | st.h, win.h |
| `config.cbang`, `keysyms.cbang`, `util.cbang` | settings, key names, helpers | config.h |
| `core/` | the screen, escape sequences, history, reflow, selection, the pty | st.c |
| `text/` | fonts: files to pixels | FreeType, fontconfig, CoreText |
| `draw/` | the picture: cells, cursor, images, overlays' drawing | x.c, render/gpu.c, macos/backend.m, renderer.m |
| `nav/` | vim navigation, search, command line, ssh name, notifications | vimnav.c, search.c, cmdline.c, sshind.c, notif.c |
| `gfx/` | Kitty graphics, occlusion, video | graphics.c, video.c, render/image_occlusion.c, video_linux.c, macos/videoplayer.m |
| `scroll/` | smooth scrolling | render/smoothscroll*.c |
| `app/` | start, loop, keys, mouse, clipboard, window, saving | x.c, persist.c, clipboard5522.c, macos/backend.m |

Parts call each other by the functions declared at the top of each file, with
the C's names. A `Line` is an int, a slot of `glyphs`; lines of the history are
packed (`core/history.cbang`) and `thistline()` unpacks one to look at; `char *`
is a `const byte[]` with a place and a length; what the C returned through pointers
is a small struct; callbacks are direct calls.

## Different from the C on purpose

Where this one does something else than the C. Everything not here should be
the same; if it isn't, it is a mistake.

**What the C gets wrong**

- Blink includes the last row and column, including a full-screen program's status line.
- With the colours reversed (`ESC[?5h`) the C loses dark backgrounds, and the
  text on them, when it paints the whole window.
- Right of a half overwritten wide character the C moves backgrounds by a cell,
  and after very many different characters it mixes some up.
- The C leaves old pixels in the last columns when a window becomes narrower,
  black ones at the edge when it grows, and bits of letters on the top row
  while scrolling glides. The thin border follows the background colour here.
- After a zoom the C's letters can be a pixel larger until the next resize.
- The C sends an empty second bracketed paste after a paste.
- A search wraps all the way to the cursor, including other matches on its starting row.
- A bad search pattern matches nothing here and can't crash. Multi-byte
  characters in brackets work, and so do `^` and `$` in repeated groups.
- A cursor or selection outside a screen that became smaller is no longer read
  outside its line; a cancelled search doesn't leave the view past the history.
- With Caps Lock on, F1 to F12 send nothing in the C, shortcuts and Shift+wheel
  do not work, and on macOS Backspace does nothing. Here Caps Lock does not
  matter to them.
- On macOS, F1 to F13 with Ctrl+Shift, Option+Shift or Ctrl+Option, and Tab with
  Ctrl+Shift or Option+Shift, send nothing. The C sends a character from macOS'
  private area (U+F704 and on) or byte 0x19.
- On macOS, with a program that has the kitty keyboard protocol on, letting go
  of an arrow, Home, End, Page Up, Page Down or an F key sends nothing, as on
  Linux. The C sends a release with a number from macOS' private area (such as
  63232), and for the keypad's Enter 3 instead of 13.
- Half of a wide character whose other half was overwritten is empty here. The C
  doesn't paint it, so old colours can show there.
- Resizing after writing the last cell keeps the next write after that cell.
  Pixel changes that leave the grid the same preserve the scrolling region.
- A wide character at the right edge wraps as part of the same line. Reflow
  keeps the cursor and images with the text even when a wide character moves down.
  The gap before a wide character is left out of copied text and disappears
  on widening, while real spaces stay. Word selection crosses the gap.
- A full-screen program that opens while reading shell history starts in
  view. Leaving it restores the shell position unless input, a reply or
  an explicit scroll has already moved the view.
- Scrolling the alternate screen leaves the shell history alone. Deleting
  lines on the screen while reading history keeps the view in place.
  Live writes and erases clear a selection on the row they touch, even
  while the view is scrolled back. A write checks both cells of a wide
  character at its destination after wrapping. History scrolling moves
  selections on the whole screen. Line edits move them within the
  affected rows. A pinned selection follows its rows through margin scrolls,
  reverse index and eviction from a full history, or ends when split or lost.
  When a scroll moves text outside the margins in the history view, those
  rows and their selection highlights are repainted too.
- Copying across a soft wrap keeps spaces between words. A wholly blank
  wrapped row still gives a line break.
- Copying a selection ignores a pending click and a selection on the other
  screen, just as highlighting does. Releasing a drag on the other screen
  leaves the selection at its last visible extent. If a reply scrolls the
  hidden shell view, its selection follows the text or clears when it
  leaves the view.
- Double-clicking a space after a wide character leaves the preceding word
  out of the selection, as it does after a narrow character.
- Restoring a terminal started with `-e` keeps argument boundaries and
  quotes. The user's shell with `-c` or `-ic` and no further arguments
  still supplies the command itself.

**Limits**

- A saved command has room for 4096 bytes. If the quoted `-e` command
  would exceed it, restore opens a shell instead of running a fragment.
- At most 512 columns and 320 rows. At 320 rows with a full history a resize
  may lose the oldest line.
- A control string over 16 MB is dropped, and so is input over 48 MB for a
  program that stopped reading (16 MB in the C on Linux).
- A video packet has at most 16 MB, and at most 8192 of them wait. An image
  copied to the clipboard has at most 16 MB as PNG.
- Search patterns over 4096 compiled steps are refused.
- On X11 with SDL 3.4.4, forcing `SDL_RENDER_DRIVER=software` can leave the
  window surface invalid after a resize.

**Letters**

- The first time a character needs another font it shows a moment later; the
  answer is remembered.
- In fonts without hinting programs (Adwaita Sans) small raised, lowered and
  other special forms can differ slightly in shape, because the font's
  substitution table is not read.
- In overlays ª, № and some private-use symbols are hinted slightly differently.
- On macOS stand-in fonts come from a table of what macOS 15.6 answers, so own
  installed fonts and newer systems are not considered. Colour emoji differ by
  2 to 3 of 255 on average. Text under 19 real pixels follows a rule worked out
  from measurements: with SF Mono at 9 to 18 pixels under 1 of 255 on average,
  single pixels of a few round letters up to about 130, and visibly not the
  same at 8. Chinese, Japanese and Korean stand-ins differ more there, about 3
  of 255 on average, single pixels up to about 170.

**Keys, search and messages**

- `n`, `N` and live search in visual mode move the selection's end at once.
  Ctrl+E and Ctrl+Y at a scroll limit leave it with the cursor. When new
  output arrives while reading history, the visual anchor stays on its row.
- The command line's cursor never stops inside a multi-byte character.
- Overlays follow the zoom on Linux too. Notifications move at once when the
  ssh name comes or goes, and a second ssh name leaves no old box.
- A notification colour that can't be read keeps the usual one.
- On macOS Option and a letter in 8-bit mode (1034) sends the letter with its
  high bit.

**Clipboard, saving, start**

- A selection can hold up to 64 MiB of UTF-8. If there is more, a notification
  says so and both the previous selection and the clipboard keep their contents.
- A clipboard owner that doesn't answer is reported after 5 seconds, not 15.
- Saves are in `~/.local/share/st/term/data` in a format of their own. The C's are read, but the C
  can't read these. The save of a killed terminal is kept two days, and
  `--from-orphan` takes the newest.
- `-w` and `-l` are not there.
- `-o -` writes a line at a time, without zero bytes. `-o FILE` has every byte.
- Unknown sequences are passed over silently, and there are no debug messages.

**Pictures, scrolling, video**

- Large images are unpacked over several refreshes. A copied PNG has the same
  pixels, not the same bytes. A colour number outside a PNG's palette is black.
- Packets after a video's end (`k=e`) are ignored until the next flush.
- A glide's place is worked out for the moment the screen refreshes. Its log is
  `smoothscroll.log` in st's data directory, written when a glide rests;
  `ST_SMOOTHSCROLL_LOG` only switches it on.
- On the Mac video goes through the same player as on Linux, with Apple's decoder.
- The C's renderer without a graphics card is not here.
- Local echo of answers shows after the output. A selection that no longer fits
  after a resize in a full-screen program goes away.

## Rules for the code

- All files share one namespace, and a local may not have the name of a global
  or a constant. So globals and constants private to a part begin with a
  prefix of its own (`ss_`, `cmdline_`, `font_`), never a plain word like
  `lines` or `count`. Function names may be the C's, or prefixed the same way.
- Memory is state that lives on while the code is replaced. Nothing is worked
  out only once in `init` that a later version of the code would need again:
  tables are rebuilt when a version number kept beside them is old.
- Nothing waits. A tick that has nothing to do sleeps (`tick_wait`), and an
  idle terminal uses no processor time.
- Time is `now_ms()`, so that tests can set it.
- Colours are 0xRRGGBB. Places are the window's real pixels.
- Never past the tick's budget with a job half done: long loops over input
  look at `budget_left()` and go on in the next tick.
- Comments say what a thing is or why it is so, in one or two plain lines.

## Tests

`tests/` has one directory for each part. `tests/prog.sh` makes a program of
the terminal's source with a main of the test's own, to be run with
`cbang --headless`. Where the C can be built into a test (`c/tests/mocks.c`),
both get the same input and have to end the same.

`tests/whole/run.sh` runs the whole program beside the C st in nested desktops:
real programs, recordings and tables, compared pixel by pixel. `speed.py` there
compares how fast they are.
