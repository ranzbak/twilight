// The bench's side of the PC (a pty with pcend.py behind it, the time in shared memory), the Amiga's frames, and the fork that
// lets every leg start from the same booted machine.  Used by tb_chain.sv.
#include "svdpi.h"
#include <asm/termbits.h>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <fcntl.h>
#include <string>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/wait.h>
#include <signal.h>
#include <unistd.h>
#include <vector>

// ---- shared with pcend.py: 64-bit words, see there
enum { S_NOW, S_LIMIT, S_LEN, S_FILL, S_KIND, S_UP, S_SENT, S_OK, S_BAD, S_LOST, S_LATMAX, S_LATSUM, S_LAST, S_SLIMIT, S_SOUT, S_SOK, S_SBAD, S_N };
static volatile int64_t none[S_N], *shm = none;
static int master = -1;
static pid_t child;
// USB between the program and the serial chip: 1 ms each way, with at most 512 bytes under way to the card
static const int64_t USB = 1000000;
struct usb { uint8_t b; int64_t t; };
static std::deque<usb> to_card, to_pc;
static int64_t rx_next = 0, rx_lost = 0;     // the number the next frame from the PC has
static std::string term, dir;
static void make_shm(const char *name) {
	int fd = open((dir + name).c_str(), O_RDWR | O_CREAT | O_TRUNC, 0644);
	if (fd < 0 || ftruncate(fd, 4096)) { perror("shm"); exit(2); }
	shm = (volatile int64_t *)mmap(nullptr, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	close(fd);
}
extern "C" void pc_dir(const char *d) { dir = std::string(d) + "/"; make_shm("shm_boot"); }
static int64_t before = 0;                   // time that has passed for the program before the simulation started
extern "C" void pc_tick(long long ns) { shm[S_NOW] = before + ns; }
extern "C" void pc_idle(int ms) { while (ms--) { before += 1000000; shm[S_NOW] += 1000000; usleep(3000); } }
extern "C" void pc_set(int i, int v) { shm[i] = v; }
extern "C" int pc_val(int i) { return (int)shm[i]; }

extern "C" void pc_start(const char *leg) {
	std::string l = leg;
	rx_next = rx_lost = 0;
	int64_t now = shm[S_NOW];
	make_shm(("shm_" + l).c_str());
	shm[S_NOW] = now;
	master = posix_openpt(O_RDWR | O_NOCTTY | O_CLOEXEC);
	if (master < 0 || grantpt(master) || unlockpt(master)) { perror("pty"); exit(2); }
	fcntl(master, F_SETFL, O_NONBLOCK);
	struct termios2 tio;                 // no echo of the card's text before the program has set its port up, as with a real serial port
	ioctl(master, TCGETS2, &tio);
	tio.c_lflag = 0; tio.c_iflag = 0; tio.c_oflag = 0;
	ioctl(master, TCSETS2, &tio);
	std::string slave = ptsname(master), s = dir + "shm_" + l, t = dir + "pc_" + l + ".txt";
	fflush(nullptr);
	if (!(child = fork())) {
		prctl(PR_SET_PDEATHSIG, SIGKILL);
		execlp("python3", "python3", "-I", "pcend.py", slave.c_str(), s.c_str(), t.c_str(), (char *)nullptr);
		_exit(127);
	}
}
extern "C" void pc_kill() {
	if (child > 0) { kill(child, SIGKILL); waitpid(child, nullptr, 0); child = 0; }
	if (master >= 0) { close(master); master = -1; }
	to_card.clear(); to_pc.clear();
}
// the speed the program has set on its port; without a program a terminal at 115,200
extern "C" int pc_baud() {
	struct termios2 t;
	return master >= 0 && !ioctl(master, TCGETS2, &t) && t.c_ospeed >= 1200 ? (int)t.c_ospeed : 115200;
}
extern "C" int pc_get() {
	uint8_t b;
	int64_t now = shm[S_NOW];
	while (master >= 0 && !to_pc.empty() && to_pc.front().t <= now) {
		if (write(master, &to_pc.front().b, 1) != 1) printf("BENCH: the pty takes nothing\n");
		to_pc.pop_front();
	}
	while (master >= 0 && to_card.size() < 512 && read(master, &b, 1) == 1) to_card.push_back({ b, now + USB });
	if (to_card.empty() || to_card.front().t > now) return -1;
	b = to_card.front().b;
	to_card.pop_front();
	return b;
}
extern "C" void pc_put(int b) {
	if (master < 0) term += (char)b;
	else to_pc.push_back({ (uint8_t)b, shm[S_NOW] + USB });
}
extern "C" void term_clear() { term.clear(); }
extern "C" int term_len() { return (int)term.size(); }
extern "C" int term_find(const char *s) { return (int)term.find(s); }
extern "C" int pc_log_find(const char *leg, const char *s) {
	std::string t; char b[4096]; size_t n;
	if (FILE *f = fopen((dir + "pc_" + leg + ".txt").c_str(), "rb")) { while ((n = fread(b, 1, sizeof b, f))) t.append(b, n); fclose(f); }
	return (int)t.find(s);
}
extern "C" void term_save(const char *name) {
	if (FILE *f = fopen((dir + name).c_str(), "wb")) { fwrite(term.data(), 1, term.size(), f); fclose(f); }
}

// ---- Ethernet frames: MAC addresses, 88B5, kind (1 data, 2 echo wanted), direction, number and time (big endian), then bytes
// that follow from the number.  pcend.py has the same function.
typedef std::vector<uint8_t> bytes;
static const uint8_t amiga[6] = { 0, 0x80, 0x10, 0x4F, 0x41, 1 }, pc[6] = { 2, 1, 2, 3, 4, 5 };
static void body(bytes &f, uint32_t seq, int dirn, int fill) {
	uint32_t x = (seq * 2654435761u) ^ (dirn * 0x5A5A5A5Au) ^ 1u;
	for (size_t i = 28; i < f.size(); i++) {
		x ^= x << 13; x ^= x >> 17; x ^= x << 5;
		f[i] = fill ? fill : x & 0xFF;
	}
}
static uint32_t be(const uint8_t *p, int n) { uint32_t v = 0; while (n--) v = v << 8 | *p++; return v; }
static uint32_t crc32(const uint8_t *p, size_t n) {
	uint32_t c = ~0u;
	while (n--) { c ^= *p++; for (int k = 0; k < 8; k++) c = c & 1 ? c >> 1 ^ 0xEDB88320u : c >> 1; }
	return ~c;
}
static bytes tx, rx, echo;

// ---- oaserial.device's protocol, with a program on the Amiga that reads what comes and, if wanted, writes without end.
// Its bytes are a table that repeats; pcend.py has the same one.
extern "C" {
#include "../../amiga_sw/OaSerial/proto.c"
}
static struct oa ser;
static uint8_t ser_txb[32768], ser_rxb[32768], ser_tab[65521];
static uint32_t ser_out, ser_in, ser_wrong;
static uint32_t now_ms() { return (uint32_t)(shm[S_NOW] / 1000000); }
extern "C" void ser_open() {
	uint32_t x = 1;
	for (uint8_t &b : ser_tab) { x ^= x << 13; x ^= x >> 17; x ^= x << 5; b = (uint8_t)x; }
	oa_init(&ser, 0x12345678, ser_txb, sizeof ser_txb, ser_rxb, sizeof ser_rxb, now_ms());
}
static int ser_frame(int more) {                                  // the next frame for the card in tx, 0: none
	uint8_t b[1024];
	for (uint32_t n, i; (n = oa_read(&ser, b, sizeof b)); ser_in += n)
		for (i = 0; i < n; i++) ser_wrong += b[i] != ser_tab[(ser_in + i) % sizeof ser_tab];
	while (more && ser.txsize - (ser.end - ser.una) >= sizeof b) {
		for (uint32_t i = 0; i < sizeof b; i++) b[i] = ser_tab[(ser_out + i) % sizeof ser_tab];
		ser_out += oa_write(&ser, b, sizeof b);
	}
	static const uint8_t oanet[6] = { 2, 0x4F, 0x41, 0, 0, 1 };
	tx.assign(14 + OA_FRAME, 0);
	for (int i = 0; i < 6; i++) { tx[i] = ser.peer ? oanet[i] : 0xFF; tx[6 + i] = amiga[i]; }
	tx[12] = OA_TYPE >> 8; tx[13] = OA_TYPE & 0xFF;
	uint32_t n = oa_out(&ser, &tx[14], now_ms());
	if (!n) return 0;
	tx.resize(n + 14 < 60 ? 60 : n + 14);
	return (int)tx.size();
}
extern "C" int ser_val(int i) { return i == 0 ? ser_out : i == 1 ? ser_in : i == 2 ? ser_wrong : ser.peer != 0; }
static int64_t rx_latmax = 0, rx_latsum = 0;
extern "C" int am_tx(int seq, int len, int fill, int kind) {       // -> its length
	if (kind == 2) { tx = echo; for (int i = 0; i < 6; i++) { tx[i] = pc[i]; tx[6 + i] = amiga[i]; } return (int)tx.size(); }
	if (kind == 3) return ser_frame(len);
	tx.assign(len, 0);
	for (int i = 0; i < 6; i++) { tx[i] = pc[i]; tx[6 + i] = amiga[i]; }
	int64_t t = shm[S_NOW];
	tx[12] = 0x88; tx[13] = 0xB5; tx[14] = 1; tx[15] = 1;
	for (int i = 0; i < 4; i++) tx[16 + i] = seq >> (24 - 8 * i);
	for (int i = 0; i < 8; i++) tx[20 + i] = t >> (56 - 8 * i);
	body(tx, seq, 1, fill);
	return len;
}
extern "C" int am_tx_w(int i) { return tx[2 * i] << 8 | (2 * i + 1 < (int)tx.size() ? tx[2 * i + 1] : 0); }
extern "C" void am_rx_w(int w) { rx.push_back(w >> 8 & 0xFF); rx.push_back(w & 0xFF); }
// a frame is complete, len with its FCS: 0 right, 1 right and an echo is wanted, -1 damaged
extern "C" int am_rx_end(int len) {
	int r = -1;
	rx.resize(len);
	if (len >= 32) {
		uint32_t fcs = rx[len - 1] << 24 | rx[len - 2] << 16 | rx[len - 3] << 8 | rx[len - 4];
		bool ok = crc32(rx.data(), len - 4) == fcs;
		rx.resize(len - 4);
		if (ok && be(&rx[12], 2) == OA_TYPE && !memcmp(rx.data(), amiga, 6)) r = oa_in(&ser, &rx[14], len - 18, now_ms()) ? 2 : -1;
		bytes want = rx;
		uint32_t seq = be(&rx[16], 4);
		body(want, seq, 0, (int)shm[S_FILL]);
		if (r < 0 && ok && want == rx && !memcmp(rx.data(), amiga, 6) && be(&rx[12], 2) == 0x88B5 && rx[15] == 0) {
			int64_t lat = shm[S_NOW] - ((int64_t)be(&rx[20], 4) << 32 | be(&rx[24], 4));
			if ((int64_t)seq < rx_next) r = -1;          // twice, or out of order
			else {
				rx_lost += seq - rx_next; rx_next = seq + 1;
				rx_latsum += lat; if (lat > rx_latmax) rx_latmax = lat;
				r = rx[14] == 2;
				if (r) echo = rx;
			}
		}
	}
	rx.clear();
	return r;
}
extern "C" int am_rx_stat(int i) { return (int)(i == 0 ? rx_lost : i == 1 ? rx_latmax / 1000 : rx_next ? rx_latsum / rx_next / 1000 : 0); }
extern "C" void am_rx_zero() { rx_latmax = 0; }

// not $finish: it waits for Verilator's threads, which a forked child does not have
extern "C" void leg_exit(int bad) { fflush(nullptr); _exit(bad); }

// ---- after the boot this process waits at the FIFO "legs" for lines "<ms> <leg>,<leg>..." (run.sh leg) and forks one child per
// leg, one after the other; it prints what each says into the FIFO "done".  "quit" ends it.
static int leg_len;
extern "C" int leg_ms() { return leg_len; }
extern "C" const char *split() {
	static std::string leg;
	char line[1024];
	fflush(nullptr);
	if (FILE *f = fopen((dir + "ready").c_str(), "w")) fclose(f);
	for (;;) {
		FILE *in = fopen((dir + "legs").c_str(), "r");
		if (!in || !fgets(line, sizeof line, in)) _exit(2);
		fclose(in);
		if (!strncmp(line, "quit", 4)) _exit(0);
		std::string l = line;
		leg_len = atoi(line);
		l = l.substr(l.find(' ') + 1);
		while (!l.empty() && l.back() == '\n') l.pop_back();
		FILE *out = fopen((dir + "done").c_str(), "w");
		while (!l.empty()) {
			size_t k = l.find(',');
			leg = l.substr(0, k);
			l = k == std::string::npos ? "" : l.substr(k + 1);
			pid_t p = fork();
			if (!p) {
				prctl(PR_SET_PDEATHSIG, SIGKILL);
				if (!freopen((dir + leg + ".log").c_str(), "w", stdout)) _exit(2);
				return leg.c_str();
			}
			int st;
			waitpid(p, &st, 0);
			FILE *f = fopen((dir + leg + ".log").c_str(), "r");
			char b[1024];
			bool verdict = false;
			while (f && fgets(b, sizeof b, f)) { fputs(b, out); verdict |= !strncmp(b, "NET CHAIN", 9); }
			if (f) fclose(f);
			if (!verdict) fprintf(out, "NET CHAIN FAIL %s: status %x\n", leg.c_str(), st);
			fflush(out);
		}
		fclose(out);
	}
}
