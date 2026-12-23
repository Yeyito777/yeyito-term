/* What the C st makes of the cases of png_cases.py: stb_image and zlib, as
 * graphics.c uses them. One line for each, the same as png_test.cbang prints. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <zlib.h>
#define STBI_ONLY_PNG
#define STBI_NO_STDIO
#define STBI_NO_HDR
#define STBI_NO_LINEAR
#define STBI_MAX_DIMENSIONS 8192
#define STB_IMAGE_IMPLEMENTATION
#include "../../../vendor/stb_image.h"

static int hash(const unsigned char *p, size_t n) {
	unsigned h = 0;
	size_t i;
	for (i = 0; i + 4 <= n; i += 4)
		h = h * 31 + (p[i] | p[i+1] << 8 | p[i+2] << 16 | (unsigned)p[i+3] << 24);
	for (; i < n; i++)
		h = h * 31 + p[i];
	return (int)h;
}

int main(int argc, char **argv) {
	static unsigned char out[16777216];
	FILE *f = fopen(argv[1], "rb");
	int head[2], i, w, h, c, timed = argc > 2;
	for (i = 0; fread(head, 4, 2, f) == 2 && head[0] >= 0; i++) {
		unsigned char *data = malloc(head[1] + 1);
		struct timespec a, b;
		if (fread(data, 1, head[1], f) != (size_t)head[1]) return 1;
		clock_gettime(CLOCK_MONOTONIC, &a);
		if (head[0] == 1) {
			z_stream z = {0};
			int s;
			z.next_in = data; z.avail_in = head[1];
			z.next_out = out; z.avail_out = sizeof out;
			inflateInit(&z);
			s = inflate(&z, Z_NO_FLUSH);
			if (s == Z_STREAM_END) printf("%d zlib %d %d\n", i, (int)z.total_out, hash(out, z.total_out));
			else printf("%d zlib bad\n", i);
			inflateEnd(&z);
		} else if (!stbi_info_from_memory(data, head[1], &w, &h, &c)) {
			printf("%d png no\n", i);
		} else {
			unsigned char *p = stbi_load_from_memory(data, head[1], &w, &h, &c, 4);
			if (p) printf("%d png %d %d %d\n", i, w, h, hash(p, (size_t)w * h * 4));
			else printf("%d png %d %d bad\n", i, w, h);
			free(p);
		}
		clock_gettime(CLOCK_MONOTONIC, &b);
		if (timed) printf("  %.2f ms\n", (b.tv_sec - a.tv_sec) * 1e3 + (b.tv_nsec - a.tv_nsec) / 1e6);
		free(data);
	}
	return 0;
}
