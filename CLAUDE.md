You're in my st fork's source.
This fork coordinates with zsh through .zshrc to be able to do a lot of its operations.
You can check the zsh config required for many of the features in this terminal to work in: README.md.
Make sure to modify the required zsh config in README.md if you make a change that needs a change in it.

## REFERENCE DOCS

| When user mentions... | Read this first |
|-----------------------|-----------------|
| **line highlight**, cursor line, curline, nav highlight | `reference/line-highlight.md` |
| **forced nav mode**, Shift+Escape, TUI navigation, alt screen nav | `reference/forced-nav-mode.md` |
| **debug mode**, `-d` flag, prompt overlay, prompt highlight | `reference/debug-mode.md` |
| **Ctrl+number**, function keys, F14-F24, screen percentage, Unicode insert | `reference/function-keys.md` |
| **notification**, notify, popup, `_ST_NOTIFY`, notification internals | `reference/notifications.md` |
| **st-notify**, st-notify usage, st-notify options, send notification | `reference/st-notify.md` |
| **cwd**, `_ST_CWD`, OSC 779, working directory, spawntermhere | `reference/cwd-property.md` |
| **smooth scroll**, pixel scrolling, trackpad momentum, scroll animation, scroll regions, DECSCLM | `reference/smooth-scroll.md` |
| **app-driven smooth scrolling**, mode 2032, OSC 2032, TUI scroll animation protocol | `docs/app-smooth-scroll.md` |
| **video**, st-play, a=v, VideoToolbox, video playback, mpv --vo=kitty | `docs/video.md` |
| **images**, Kitty graphics, placements, image occlusion | `docs/kitty-graphics.md` |
| **modifier report**, mode 7778, Shift without moving the mouse, flagsChanged | `docs/modifier-report.md` |
| **warm spare**, `--spare`, instant launch, st-aerospace-launch, spawn request | `reference/warm-spare.md` |

The files in `reference/` and `docs/` were written for the C version: what they
say of behaviour holds, the C files they name are in `c/`. `DESIGN.md` has the
table from those to the C! ones.

## CODE ORGANIZATION
- `DESIGN.md` - **read first**: parts, rules for the code, what differs from the C on purpose, tests
- `changeable/` - the whole program in C! (language: `~/Workspace/active-development/cbang/LANGUAGE.md`)
- `install.sh` - install and update; open windows change to the new code, so run the tests first
- `tests/` - one directory for each part; most compare with the C
- `play/` - st-play, `scripts/` - helper commands, `mac/` - what the app bundle needs
- `c/` - the C version, archived in December 2026. It is the reference for the tests; no new features go there

## TERMINOLOGY & IDIOMS

### Nav mode (vim navigation mode)
- Activated by pressing Escape in the terminal (when zsh is in vi command mode)
- Allows vim-like navigation through terminal history using h/j/k/l, Ctrl+u/d, etc.
- Controlled by `vimnav.mode`: `VIMNAV_INACTIVE`, `VIMNAV_NORMAL`, `VIMNAV_VISUAL`, `VIMNAV_VISUAL_LINE`
- Check with `tisvimnav()` - returns true if nav mode is active

### Prompt space vs history
- **Prompt space**: The current command line area where zsh has cursor control (the prompt + any text being typed)
- **History**: Lines above the prompt containing previous command output - nav mode can scroll through this
- `vimnav_is_prompt_space(y)`: Returns true if screen row y is within the prompt/command area
- `term.scr`: Scroll offset - 0 means viewing bottom (prompt visible), >0 means scrolled up into history

### Snap to prompt
- When pressing editing keys (x, d, c, D, etc.) while scrolled up viewing history, the terminal "snaps back" to the prompt line and passes the key to zsh
- Implemented via `vimnav_snap_to_prompt()` which scrolls down and syncs cursor position

### zsh coordination
- This terminal works closely with zsh's vi mode
- zsh reports cursor position and visual selection state to st via OSC escape sequences
- `vimnav.zsh_cursor`: Cursor position within the command line (reported by zsh)
- `vimnav.zsh_visual`: Whether zsh is in visual selection mode
- Keys in prompt space are passed through to zsh; keys in history are handled by st's nav mode

### Scrollback history buffer
- Lines that scrolled off the screen are packed (`core/history.cbang`); `thistline()` unpacks one
- `term.scr`: How many lines we're scrolled back (0 = at bottom)
- `TLINE(y)` macro: Returns the correct line (from history or screen) based on scroll position

### Alt screen
- Alternate screen buffer used by programs like vim, less, htop
- `IS_SET(MODE_ALTSCREEN)`: Check if alt screen is active
- History/scrollback is disabled in alt screen mode

## CUSTOM OSC ESCAPE SEQUENCES

This st fork uses custom OSC (Operating System Command) escape sequences for zsh coordination.
These are handled in `strhandle()` in `core/`. **Do not reuse these numbers for new features.**

### OSC 777 - Vim mode and cursor sync
Used for nav mode coordination between zsh and st.

| Sequence | Direction | Description |
|----------|-----------|-------------|
| `\033]777;vim-mode;enter\a` | zsh → st | Enter nav mode (zsh entered vi command mode) |
| `\033]777;vim-mode;exit\a` | zsh → st | Exit nav mode (zsh exited vi command mode) |
| `\033]777;cursor;POS\a` | zsh → st | Report cursor position (POS = integer offset in command line) |
| `\033]777;visual;start;ANCHOR;TYPE\a` | zsh → st | Start visual selection (ANCHOR = integer, TYPE = "char" or "line") |
| `\033]777;visual;end\a` | zsh → st | End visual selection |

### OSC 779 - CWD reporting
Used to publish the shell's working directory as an `_ST_CWD` X11 window property.

| Sequence | Direction | Description |
|----------|-----------|-------------|
| `\033]779;PATH\a` | zsh → st | Set _ST_CWD property to PATH |

### OSC 778 - SSH indicator
Used to show/hide the SSH connection indicator overlay.

| Sequence | Direction | Description |
|----------|-----------|-------------|
| `\033]778;ssh;HOSTNAME\a` | shell → st | Show SSH indicator with hostname |
| `\033]778;ssh;exit\a` | shell → st | Hide SSH indicator and reset remote application input modes |

### Custom X11 properties

| Property | Set by | Description |
|----------|--------|-------------|
| `_ST_CWD` | OSC 779 (zsh → st) | Shell's current working directory |
| `_ST_NOTIFY` | External (xprop → st) | Notification message; st shows overlay popup, auto-dismisses after timeout. Property is deleted after reading. Use `scripts/st-notify <pid> "msg"` or set directly with `xprop`. |
| `_ST_SAVE_CMD` | External (xprop → st) | Override restore command for dwm persist. When set, this command is saved as `altcmd=` instead of the OSC 780 reported command. Property is deleted after reading. Use `scripts/st-save-cmd <pid> "cmd"` or set directly with `xprop`. |

### Reserved OSC numbers
- **777**: Nav mode / vim coordination (TAKEN)
- **778**: SSH indicator (TAKEN)
- **779**: CWD reporting (TAKEN)
- **0-112**: Standard OSC sequences (title, colors, etc.)

When adding new features requiring OSC sequences, use **780+** to avoid conflicts.

## QA
After a change run the tests of its part, and all of them before installing: `tests/run.sh`.

### Bug fixes and regressions
When fixing bugs, regressions, or anything described as "broken", "not working", "crashed", etc:
1. Fix the issue
2. **Automatically** add a test that verifies the fix (do not ask, just do it)
3. Run `tests/run.sh`; done when all pass

A change of the memory (`schema.cbang` and globals) must survive `cbang apply` on
open terminals with a full history: see migrations in `DESIGN.md`.
