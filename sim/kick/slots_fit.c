// slots_fit <recording of slots.sv> <step|0: all, without the sizes> [letters] [lines of the FIFO, 124]
// What slot 1 did in each step of slots.c, and whether a picture of each of Apollo's 21 sizes (eaga_raster.v) in 1 to 4 bytes a pixel can be
// fetched in the rounds that were free, 16 bytes each.  A cell: lines a picture, then the lowest level of the FIFO / rounds in which it was dry,
// the worst of four places of the picture in the recording.
//   h  never two rounds one after the other (sdram_ctrl's sound port)   s  every fourth round is somebody else's (sound, CD, the OSD's CPU)
//   f  in front of the CPU's reads and writes of slot 1
//	gcc -O2 -o build/slots_fit slots_fit.c && build/slots_fit build/m2.slots 316 hs
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef struct { int w, h, cpp, clk, lines; } Size;
static const Size S[22] = { {0}, {320,200,16,10208,222}, {320,240,16,8784,258}, {320,256,16,8064,281}, {640,400,8,5408,419}, {640,480,6,4496,504}, {640,512,6,4128,549},
	{960,540,4,4032,562}, {480,270,16,7840,289}, {304,224,16,8784,258}, {1280,720,2,3008,753}, {640,360,8,5856,387}, {800,600,4,3632,624}, {1024,768,2,2832,800},
	{720,576,5,3776,600}, {848,480,5,4496,504}, {640,400,8,5408,419}, {1920,1080,1,2048,1106}, {1280,1024,1,2128,1065}, {1280,800,2,2720,833}, {1440,900,1,2416,938}, {720,405,7,5344,424} };
static int front, half, steal, depth = 124;
static int is_free(char c) { return c == '.' || (front && (c == 'r' || c == 'w')); }
static int run(const char *t, int n, const Size *z, int bpp, long start, long *dry)
{
	const long per = (long)z->clk * z->lines, blank = z->lines - z->h, row = ((long)z->w * bpp + 15) / 16, act = (long)z->w * z->cpp, total = row * z->h;
	long got = 0, low = depth, d = 0; int last = 0;
	for (long k = 0; k * 16 < per; k++) {
		const long v = k * 16 / z->clk, h = k * 16 % z->clk, back = z->clk - act;      // the blank comes first, in a line and in a picture
		long used = 0;
		if (v >= blank) used = (v - blank) * row + (h > back ? ((h - back) * row + act - 1) / act : 0);
		if (used > total) used = total;
		if (used > got) { d++; if (got - used < low) low = got - used; got = used; }   // dry: shown wrong, and not asked for any more
		else if (got < total && v >= blank && got - used < low) low = got - used;
		last = is_free(t[(start + k) % n]) && got < total && got - used < depth && v > 1 && !(half && last) && !(steal && (k & 3) == 3);
		got += last;
	}
	*dry = d;
	return low;
}
int main(int c, char **v)
{
	static char line[4096];
	FILE *f = c > 2 ? fopen(v[1], "r") : 0;
	if (!f) { fprintf(stderr, "slots_fit <recording> <step|0> [hsf] [lines]\n"); return 2; }
	char *t = malloc(1 << 27);
	const int want = atoi(v[2]);
	if (c > 3) front = !!strchr(v[3], 'f'), half = !!strchr(v[3], 'h'), steal = !!strchr(v[3], 's');
	if (c > 4) depth = atoi(v[4]);
	for (int cur = -1, n = 0;;) {
		char *l = fgets(line, sizeof line, f);
		if (l && *l != '=') { const int m = strcspn(l, "\n"); memcpy(t + n, l, m); n += m; continue; }
		if (cur >= 100 && n > 100000 && (!want || want == cur)) {
			enum { W = 443 };                         // rounds in a line of the chipset
			int k[128] = {0}, gap = 0, g = 0, s = 0, poor = W;
			for (int i = 0; i < n; i++) {
				k[(int)t[i]]++;
				g = is_free(t[i]) ? 0 : g + 1; if (g > gap) gap = g;
				s += is_free(t[i]) - (i >= W ? is_free(t[i - W]) : 0); if (i >= W - 1 && s < poor) poor = s;
			}
			printf("%d  %6d rounds  free %4.1f%%, poorest line %3.0f%%, longest wait %d | Agnus %4.1f  CPU on the chip bus %4.1f  read %4.1f  write %4.1f  refresh %3.1f\n",
				cur, n, 100. * k['.'] / n, 100. * poor / W, gap, 100. * k['D'] / n, 100. * k['P'] / n, 100. * k['r'] / n, 100. * k['w'] / n, 100. * k['R'] / n);
			if (want) for (int z = 1; z < 22; z++) {
				printf("  %2d %4dx%-4d", z, S[z].w, S[z].h);
				for (int b = 1; b < 5; b++) {
					int low = depth; long dry = 0;
					for (int o = 0; o < 4; o++) { long d; const int x = run(t, n, &S[z], b, (long)n * o / 4, &d); if (x < low) low = x; if (d > dry) dry = d; }
					printf("  %6ld %4d/%-6ld", ((long)S[z].w * b + 15) / 16 * S[z].h, low, dry);
				}
				printf("\n");
			}
		}
		if (!l) break;
		cur = atoi(l + 1); n = 0;
	}
	free(t);
	return 0;
}
