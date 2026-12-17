#ifndef ST_MACOS_PTY_H
#define ST_MACOS_PTY_H

#include <stddef.h>

/*
 * Native macOS PTY output bridge. Writes are copied into an ordered,
 * nonblocking queue so AppKit event handlers can never stall on a child that
 * has temporarily stopped reading its terminal input.
 */
int macos_pty_start(int fd);
void macos_pty_stop(void);
void macos_pty_write(const char *data, size_t length);
#ifdef __BLOCKS__
/* Single paste producer. Resume on main after pending writes drain.
 * A new callback (or NULL) replaces a waiting one. */
void macos_pty_resume_paste(void (^callback)(void));
#endif
/* How many writes were queued so far (on the main thread). */
unsigned long macos_pty_writes(void);

/* Exposed for diagnostics and the backpressure regression test. */
size_t macos_pty_pending(void);

#endif
