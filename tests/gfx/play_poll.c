/* Build the real sender with a counter for polling without a wait. */
#define _POSIX_C_SOURCE 200809L
#define _DEFAULT_SOURCE
#define _DARWIN_C_SOURCE
#include <stddef.h>
#include "selectpoll.h"
static int counted_poll(struct pollfd *, int, int);
#define select_poll counted_poll
#undef _POSIX_C_SOURCE
#undef _DEFAULT_SOURCE
#undef _DARWIN_C_SOURCE
#include "st-play.c"
#undef select_poll

static int
counted_poll(struct pollfd *fds, int n, int timeout)
{
	static unsigned spins;
	if (app.media_done && !timeout && ++spins > 1000) {
		fprintf(stderr, "st-play busy polling after the end\n");
		exit(1);
	}
	return select_poll(fds, n, timeout);
}
