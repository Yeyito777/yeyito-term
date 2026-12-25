/* The operations of video_cases.py done by the C st's graphics.c, video.c and
 * render/video_linux.c on a clock of the test's; video_test.cbang prints the same. */
#include <unistd.h>
/* one thread a decoder, as C! has for pictures of this size: more hold some back */
#define sysconf(x) 1
#include "../../c/render/video_linux.c"
static int64_t clock_now = 1000000;
static int64_t test_clock(void) { return clock_now; }
/* as many open as the C! allows */
#undef VIDEO_MAX_OPEN
#define VIDEO_MAX_OPEN 16
#include "../../c/graphics.c"

static Glyph line[80];
static int rowof(Line l, int alt) { (void)l; (void)alt; return 0; }

static int idle(VideoPlayer *p) {
	int video, audio, full;
	pthread_mutex_lock(&p->ring.lock);
	full = p->has_audio && p->ring.pushed - p->ring.pulled == p->ring.capacity;
	pthread_mutex_unlock(&p->ring.lock);
	pthread_mutex_lock(&p->lock);
	video = !p->has_video || (!__atomic_load_n(&p->vbusy, __ATOMIC_RELAXED) &&
	    ((p->vroom && vl_frames_full(p, p->vroom)) || (!p->vq.head && (!p->eos || p->vdrained))));
	audio = !p->has_audio || (!__atomic_load_n(&p->abusy, __ATOMIC_RELAXED) && (full || (!p->aq.head && (!p->eos || p->adrained))));
	pthread_mutex_unlock(&p->lock);
	return video && audio;
}
/* Ticks, each with the decoders at rest, until nothing more comes of them. */
static double due;
static void settle(void) {
	struct timespec ts = {0, 200000};
	VideoPlayer *p;
	int i, tries = 0;
	for (i = 0; i < 4; i++) {
		for (; tries < 5000; tries++) {
			for (p = vl_players; p && idle(p); p = p->next);
			if (!p) break;
			nanosleep(&ts, NULL);
		}
		due = video_linux_tick(NULL);
	}
	if (tries >= 5000) printf("not settled\n");
}
int main(int argc, char **argv) {
	FILE *f = fopen(argv[1], "rb");
	unsigned char *at;
	long size;
	int n, k = 0, i, rest = 1;
	alarm(60);
	fseek(f, 0, SEEK_END); size = ftell(f); rewind(f);
	at = malloc(size);
	if (fread(at, 1, size, f) != (size_t)size) return 1;
	vl_clock = test_clock; vl_null_audio = 1;
	graphics_set_video_backend(video_linux_backend());
	for (;; k++) {
	if (*at != 'D' && !rest) { settle(); rest = 1; }
	switch (*at++) {
	case '.': return 0;
	case 'W': memcpy(&n, at, 4); at += 4; clock_now += n; settle(); printf("%d due %.0f\n", k, due < 0 ? -1.0 : (double)(int64_t)due); break;
	case 'R': { int phase; memcpy(&n, at, 4); memcpy(&phase, at + 4, 4); at += 8; video_linux_set_vblank(n, n ? clock_now + phase : VIDEO_TIME_NONE); settle(); break; }
	case 'Z': {
		static char piece[1400000];
		GraphicsCommandResult r;
		int id, mb;
		memcpy(&id, at, 4); memcpy(&mb, at + 4, 4); at += 8;
		n = sprintf(piece, "Ga=v,i=%d,k=d,m=1;AAEAAAAAAAAA", id);
		graphics_handle_apc(piece, n, line, 0, 0, 10, 20, 12, rowof, 1, &r);
		for (i = 0; i < mb; i++) {
			n = sprintf(piece, "Gm=%d;", i + 1 < mb);
			memset(piece + n, 'A', 1398100);
			graphics_handle_apc(piece, n + 1398100, line, 0, 0, 10, 20, 12, rowof, 1, &r);
		}
		settle();
		r.response[r.response_len] = 0;
		for (i = 0; r.response[i]; i++) if (r.response[i] == 27) r.response[i] = '^';
		printf("%d big %s\n", k, r.response);
		break;
	}
	case 'A': case 'D': {
		int packet = at[-1] == 'D';
		GraphicsCommandResult r;
		VideoPlayer *p;
		int64_t sum = 0;
		memcpy(&n, at, 4); at += 4;
		graphics_handle_apc((char *)at, n, line, 0, 0, 10, 20, 12, rowof, 1, &r);
		at += n;
		if (packet) { rest = 0; break; }
		/* A flush ends the smoothing of the sound's clock too, as in the C!:
		 * the C goes on from before it, some ms off for a second. */
		for (p = vl_players; p; p = p->next) if (!p->clock_known) p->slewing = 0;
		settle();
		r.response[r.response_len] = 0;
		for (i = 0; r.response[i]; i++) if (r.response[i] == 27) r.response[i] = '^';
		for (p = vl_players; p; p = p->next) if (p->current) sum += p->current->pts;
		if (r.response_len) printf("%d %d %s at %ld\n", k, r.redraw, r.response, (long)sum);
		break;
	}
	}
	}
}
