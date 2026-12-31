// The PC side of the tests: host <number> <line 3>: the memory of that test picture; host flip <number> <n>: the flip's buffer when picture n is in it;
// host bounds: every drawing in every picture stays inside its memory, and with a byte too few nothing is drawn at all
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "pic.h"
static int bounds(void)
{
	enum { GUARD = 1 << 20 };
	int bad = 0;
	for (int nr = 11; nr <= 10 * SIZES + KINDS; nr++) for (int less = 0; less < 2 && pic_ok(nr); less++) {
		const long n = pic_bytes(nr), all = n + 2 * GUARD;
		u8 *m = malloc(all);
		struct pic p;
		memset(m, 0xa5, all);
		if (pic_make(&p, nr, m + GUARD, n - less) == less) { printf("%d: pic_make with %d bytes less\n", nr, less); bad++; }
		test_picture(&p, "1920X1080", "STEP 4 AND 6 AND 8");
		flip_start(&p, "RIVA FAST RAM");
		for (int i = 0; i < 700; i++) flip_draw(&p, i);
		box(&p, 601, 322, 20, 20, 0xffffff); box(&p, -1, 0, 2, 2, 0); box(&p, 0, p.h - 1, 1, 2, 0);
		for (long i = 0; i < all; i++) if ((less || i < GUARD || i >= GUARD + n) && m[i] != 0xa5) { printf("%d: byte %ld written\n", nr, i - GUARD); bad++; break; }
		free(m);
	}
	printf("bounds: %s\n", bad ? "FAIL" : "PASS");
	return bad != 0;
}
int main(int c, char **v)
{
	if (c == 2 && !strcmp(v[1], "bounds")) return bounds();
	const int flip = c == 4 && !strcmp(v[1], "flip"), nr = atoi(c > 1 + flip ? v[1 + flip] : "0");
	if ((!flip && c != 3) || !pic_ok(nr)) return 2;
	u8 *mem = calloc(1, pic_bytes(nr));
	struct pic p;
	pic_make(&p, nr, mem, pic_bytes(nr));
	if (flip) { flip_start(&p, "FAST RAM"); for (int n = atoi(v[3]) & 1; n <= atoi(v[3]); n += 2) flip_draw(&p, n); }
	else { char n[20]; sprintf(n, "%dX%d", (int)p.w, (int)p.h); test_picture(&p, n, v[2]); }
	return fwrite(mem, 1, pic_bytes(nr), stdout) != pic_bytes(nr);
}
