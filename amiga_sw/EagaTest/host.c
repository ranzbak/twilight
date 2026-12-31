// The PC side of the tests: host <number> <line 3>: the memory of that test picture; host flip <number> <n>: the flip's buffer when picture n is in it
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "pic.h"
int main(int c, char **v)
{
	const int flip = c == 4 && !strcmp(v[1], "flip"), nr = atoi(v[1 + flip]);
	if ((!flip && c != 3) || !pic_ok(nr)) return 2;
	u8 *mem = calloc(1, pic_bytes(nr));
	struct pic p;
	pic_make(&p, nr, mem);
	if (flip) { flip_start(&p, "FAST RAM"); for (int n = atoi(v[3]) & 1; n <= atoi(v[3]); n += 2) flip_draw(&p, n); }
	else { char n[20]; sprintf(n, "%dX%d", (int)p.w, (int)p.h); test_picture(&p, n, v[2]); }
	return fwrite(mem, 1, pic_bytes(nr), stdout) != pic_bytes(nr);
}
