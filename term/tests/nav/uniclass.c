/* glibc's character classes for nav/uniclass.cbang: for each, the characters where
 * it begins and ends by turns, as the gaps between them, five bits a letter from
 * '0' on, 32 more when another follows; 'p' stands for the backslash. */
#include <locale.h>
#include <stdio.h>
#include <wctype.h>

int
main(void)
{
	static const char *names[] = { "alpha", "upper", "lower", "punct", "print", "graph", "cntrl", "space", "blank", "digit", "xdigit", "alnum" };
	int k, u, in, now, last;

	if (!setlocale(LC_CTYPE, "en_US.UTF-8")) return 1;
	for (k = 0; k < 12; k++) {
		wctype_t type = wctype(names[k]);
		printf("        case RX_%s: try rx_uc_decode(k, \"", names[k]);
		for (u = in = last = 0; u <= 0x110000; u++) {
			now = u < 0x110000 && iswctype(u, type) && !(u >= 0xd800 && u < 0xe000);
			if (now == in) continue;
			unsigned v = u - last;
			do {
				int c = '0' + (v & 31) + (v > 31 ? 32 : 0);
				putchar(c == '\\' ? 'p' : c);
				v >>= 5;
			} while (v);
			in = now; last = u;
		}
		printf("\");\n");
	}
	return 0;
}
