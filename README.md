# st

A terminal for Linux (X11) and macOS: vim keys through the history, smooth
scrolling, images and video, also over ssh. It is written in
[C!](https://github.com/Yeyito777/cbang), so its code can change while it
runs: an update reaches every open window, and none loses its programs.

It began as a fork of suckless [st](https://st.suckless.org). The C version of
that fork is in [`c/`](c). [How st is made](DESIGN.md) has the parts, the rules
and what differs from the C one.

## Installing

Building st needs `cbang` from commit `bbd875d` or later for large arrays and
`find`. Open windows can still update from level 31. Clone and `make` it in
`~/Workspace/active-development/cbang` or `~/Desktop/cbang`, have it on the
`PATH`, or name one with `CBANG`. For dead keys and Compose on X11 with
classic SDL2, rebuild the latest `cbang` before installing and open a new
window. An existing window keeps the input driver it started with.

```sh
./install.sh             # install, or update: open windows change to the new code
./install.sh --back      # put back the st that was there before
./install.sh --try DIR   # install below DIR and touch nothing else
```

On Linux `st` goes to `/usr/local/bin`, with `st-notify`, `st-save-cmd`, the man
page and the terminfo entry. On macOS it is `~/Applications/st.app`, with the
helper commands inside. Both get `st-play` where the ffmpeg libraries are. The
program itself, its settings (`changeable/config.cbang`) and its saves are in
`~/.local/share/st`.

## Inline images, including over SSH

`st` implements the direct-stream subset of the Kitty terminal graphics
protocol. PNG, RGB, and RGBA images can be transmitted in APC escape sequences,
split into 4096-byte base64 chunks or sent in a bounded single APC, and
optionally compressed with zlib. Both padded and unpadded base64 are accepted
for compatibility with `kitten icat`. Images
support source cropping, cell scaling, alpha, z-order, image and placement IDs,
deletion, cursor movement control, the protocol capability query, and terminal
scrollback.

Direct transmission is intentional: unlike file and shared-memory references,
it names no resources on the machine running the terminal and therefore works
unchanged through SSH. In an interactive remote shell, for example:

```sh
kitten icat --transfer-mode=stream image.png
chafa --format kitty image.png
```

Applications should use the Kitty graphics query rather than infer support from
`$TERM`; the terminal continues to identify as `st-256color`. The PTY reports
both cell and pixel dimensions, and `CSI 14 t` / `CSI 16 t` are available as
geometry-query fallbacks. `kitten icat --detect-support` reports `stream` on the
GPU renderer.

The current implementation does not accept local file, temporary-file, or
shared-memory image transfers. Animations, relative placements, and Kitty
Unicode placeholders are also not yet implemented. Kitty graphics can cross
tmux with explicitly enabled passthrough, but tmux does not natively preserve
these placements; use a direct SSH shell for the supported path.

Inline placements also participate in st's vim navigation selections as atomic
visual objects. Move onto any row occupied by an image, press `V` (or use `v`
or `Ctrl-v` to touch one of its cells), and yank with `y`. The whole placement
is highlighted and the clipboard advertises an `image/png` representation;
text-only clipboard consumers receive the Unicode object-replacement character
(`U+FFFC`) for an image-only selection. `yy` and mouse selection use the same
path. A single selected placement can be published as one system clipboard
image; selections touching multiple placements retain their normal text
representation because the clipboard has no portable multi-image target.

`Ctrl-v` block selection is terminal-owned, including on the live prompt. While
it is active it uses the same coral-red block cursor as `Shift-Escape`, suppresses
the normal current-line highlight, and does not hand movement or `J`/`K` history
jumps to zsh. Leaving block selection restores regular shell coordination.

See [Kitty graphics architecture](docs/kitty-graphics.md) for the protocol
subset, data flow, renderer integration, scrollback model, and safety limits.

## Video, including over SSH

`st` plays video with sound. The program sending it runs wherever the file
is, a remote host included, and streams compressed H.264 and AAC through the
terminal itself; `st` decodes it (with Apple's decoder on macOS, libavcodec on Linux)
and plays the sound on the machine you are sitting at. Nothing but the
terminal connection is needed, so it works unchanged in an SSH session:

```sh
st-play movie.mkv              # fullscreen, on the alternate screen
st-play --inline 20 clip.mp4   # 20 rows at the cursor, in the scrollback
yt-dlp -o - URL | st-play -    # anything libavformat reads, stdin too
```

Keys: space pauses, left/right seek 5 s, down/up 60 s, `m` mutes, `9`/`0`
change the volume, `q` quits. `st-play` measures the connection while it
plays and fits resolution and bitrate to it, and limits how much it sends
ahead so pausing, seeking and quitting answer within a fraction of a second
even on a slow link. `install.sh` puts it there if the ffmpeg libraries
are; on another machine that holds the media, `make -C play`.

Players that send raw frames as Kitty images, such as `mpv --vo=kitty`,
work too, but need a fast connection: a 720p frame is megabytes of base64.

Videos are images, so they scroll with the text, crop, stack and get
covered by menus like any image. See [Video](docs/video.md) for the
protocol (`a=v`), flow control and limits.

## AeroSpace launch integration

To open `st` on the currently focused AeroSpace workspace, bind a key to the
bundled launcher. Replace `/Users/you` with your home directory because
AeroSpace bindings do not expand `~` in executable paths:

```toml
alt-shift-enter = 'exec-and-forget /Users/you/Applications/st.app/Contents/Resources/bin/st-aerospace-launch'
alt-shift-space = 'exec-and-forget /Users/you/Applications/st.app/Contents/Resources/bin/st-aerospace-launch --inherit-cwd'
```

On macOS, `--inherit-cwd` starts in the focused native st window's PTY
child's current directory. With no st focused, or if that directory cannot
be read or accessed, it falls back to `$HOME`. Without the option, the
launcher always starts in `$HOME`. This uses the local process directory,
not a remote SSH directory.

To also reactivate the focused shell's Python venv/virtualenv, add this at
the **end** of `~/.zshrc`:

```zsh
[[ -r "$HOME/Applications/st.app/Contents/Resources/bin/st-shell-context.zsh" ]] &&
  source "$HOME/Applications/st.app/Contents/Resources/bin/st-shell-context.zsh"
```

Existing shells need to source that file once. The hook records only
`VIRTUAL_ENV` in a private per-shell file, updates it at each prompt and
before commands, and clears it on deactivation/exit. The new shell sources
that environment's `bin/activate` after its normal setup, including a working
`deactivate` function. No focused venv means a normal shell. This does not
clone arbitrary sourced shell functions, Conda environments, or remote SSH
state.

Other options: `--cwd DIR` starts in `DIR`, `-T TITLE` sets the window title
and `-e COMMAND [ARG ...]` runs a command instead of the shell, like `st -e`.
The terminal gets the launcher's environment, so a wrapper can extend `PATH`
or export variables first.

Launches are near-instant because a copy of st waits, started ahead, with its
window made and its fonts read (`cbang --spare`). A launch takes it, and the
next one is started. The window stays hidden until AeroSpace has given it its
place, so it is never seen in another. On Linux a copy waits too, for windows
opened from the same login session.

AeroSpace cannot see new windows while a macOS native fullscreen window is
focused (it lives in its own Space); a launch from there fails after a few
seconds.

# Zsh integration

To make this terminal work well with zsh, put this in your `.zshrc`:

```zsh
bindkey -v
bindkey -M viins '^?' backward-delete-char
bindkey -M viins '^H' backward-delete-char
KEYTIMEOUT=1

# Report cursor position to st (for cursor sync)
function _st_report_cursor {
  printf '\033]777;cursor;%d\a' "$CURSOR"
}

# Report visual mode state to st
function _st_report_visual {
  if [[ $REGION_ACTIVE -eq 1 ]]; then
    local type="char"
    [[ $KEYMAP == "visual-line" ]] && type="line"
    printf '\033]777;visual;start;%d;%s\a' "$MARK" "$type"
  else
    printf '\033]777;visual;end\a'
  fi
}

# Wrapper to report cursor after movement
function _st_cursor_wrapper {
  zle ".$WIDGET"
  _st_report_cursor
  _st_report_visual
}

# Wrap common movement widgets to report cursor position
for widget in vi-forward-char vi-backward-char vi-forward-word vi-forward-word-end \
              vi-backward-word vi-beginning-of-line vi-end-of-line \
              vi-goto-column forward-char backward-char forward-word backward-word \
              beginning-of-line end-of-line; do
  zle -N $widget _st_cursor_wrapper
done

# Wrap visual mode widgets
function _st_visual_wrapper {
  zle ".$WIDGET"
  _st_report_cursor
  _st_report_visual
}
for widget in visual-mode visual-line-mode; do
  zle -N $widget _st_visual_wrapper 2>/dev/null  # May not exist in all zsh versions
done

# Wrap text object widgets (for viw, viW, etc.)
for widget in select-in-word select-a-word select-in-blank-word select-a-blank-word \
              select-in-shell-word select-a-shell-word; do
  zle -N $widget _st_cursor_wrapper
done

function zle-keymap-select {
  if [[ $KEYMAP == vicmd ]]; then
    echo -ne '\e[2 q'
    printf '\033]777;vim-mode;enter\a'
  else
    echo -ne '\e[6 q'
    printf '\033]777;vim-mode;exit\a'
  fi
  _st_report_cursor
  _st_report_visual
}
zle -N zle-keymap-select
echo -ne '\e[6 q'
function zle-line-init {
  echo -ne '\e[6 q'
  printf '\033]777;vim-mode;exit\a'
  _st_report_cursor
}
zle -N zle-line-init
function zle-line-finish {
  printf '\033]777;vim-mode;exit\a'
  printf '\033]777;visual;end\a'
}
zle -N zle-line-finish
bindkey -M vicmd 'j' self-insert
bindkey -M vicmd 'k' self-insert
bindkey -M vicmd 'J' down-line-or-history
bindkey -M vicmd 'K' up-line-or-history

# Make zsh's visual mode highlight invisible (st renders the selection instead)
zle_highlight=(region:none)

# Report cwd to st (native window metadata on macOS, _ST_CWD on X11)
function chpwd {
  printf '\033]779;%s\a' "$PWD"
}
chpwd  # report initial directory

ssh() {
  local host="${@: -1}"
  printf '\033]778;ssh;%s\007' "$host"
  # The always block runs even when Ctrl+C kills ssh before it connects
  # (zsh aborts the function then, so a plain trailing printf is skipped).
  # Exit also tells st to discard remote TUI input modes if SSH disconnected
  # before the remote application could restore them.
  { command ssh "$@" } always { printf '\033]778;ssh;exit\007' }
}
```
