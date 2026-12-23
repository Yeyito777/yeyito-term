# st, in C!

This directory is st rewritten in the C! language. The C program in the
directory above is the reference: same behaviour, same look, same escape
sequences, same speed or better. Until the owner switches, the C one is what
is installed.

    cbang --many --allow pty,clipboard,files --class St term

`cbang apply term` changes every open terminal at once and none loses its
shell. C! itself: `~/Workspace/active-development/cbang` (LANGUAGE.md first,
then COLLECTIONS.md, GPU.md, LIVE.md).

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
the C's names. A `Line` is an int, a slot of `glyphs`; `char *` is a
`const byte[]` with a place and a length; what the C returned through pointers
is a small struct; callbacks are direct calls.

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
`cbang --headless`. Where the C can be built into a test (`../tests/mocks.c`),
both get the same input and have to end the same.
