// What a2065.cpp needs of the rest of UAE; run.sh lets all its #includes end here.
#pragma once
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
typedef uint8_t uae_u8; typedef uint16_t uae_u16; typedef uint32_t uae_u32; typedef uint64_t uae_u64; typedef uint32_t uaecptr; typedef char TCHAR;
#define A2065
#define _T(x) x
#define _stprintf sprintf
#define write_log(...) ((void)0)
#define REGPARAM2
#define M68K_GETPC 0
#define xfree free
#define xcalloc(t, n) ((t *)calloc(n, sizeof(t)))
struct addrbank {
	uae_u32 (*lget)(uaecptr), (*wget)(uaecptr), (*bget)(uaecptr);
	void (*lput)(uaecptr, uae_u32), (*wput)(uaecptr, uae_u32), (*bput)(uaecptr, uae_u32);
	uae_u8 *(*xlate)(uaecptr); int (*check)(uaecptr, uae_u32);
	void *a, *b; const char *name;
	uae_u32 (*lgeti)(uaecptr), (*wgeti)(uaecptr);
	int flags, r, w;
};
#define ABFLAG_IO 0
#define S_READ 0
#define S_WRITE 0
#define DECLARE_MEMORY_FUNCTIONS(n) \
	static uae_u32 n##_lget(uaecptr), n##_wget(uaecptr), n##_bget(uaecptr), n##_lgeti(uaecptr), n##_wgeti(uaecptr); \
	static void n##_lput(uaecptr, uae_u32), n##_wput(uaecptr, uae_u32), n##_bput(uaecptr, uae_u32); \
	uae_u8 *n##_xlate(uaecptr); int n##_check(uaecptr, uae_u32)
static inline uae_u8 *default_xlate(uaecptr) { return nullptr; }
static inline void map_banks_z2(addrbank *, int, int) {}
static inline void expamem_next(addrbank *, void *) {}
static inline void expamem_shutup(addrbank *) {}
static int uae_int_requested;
static struct { char a2065name[8]; } currprefs = { "bench" };
struct netdriverdata { const char *name; uae_u8 mac[6]; };
typedef void ethernet_gotfunc(void *, const uae_u8 *, int);
typedef int ethernet_getfunc(void *, uae_u8 *, int *);
void ethernet_trigger(netdriverdata *, void *);
static netdriverdata stub_td = { "bench", { 0, 0, 0, 4, 3, 2 } };
static inline bool ethernet_enumerate(netdriverdata **td, const char *) { *td = &stub_td; return true; }
static inline int ethernet_open(netdriverdata *, void *, void *, ethernet_gotfunc *, ethernet_getfunc *, int) { return 1; }
static inline void ethernet_close(netdriverdata *, void *) {}
static inline int ethernet_getdatalenght(netdriverdata *) { return 4; }
uint32_t crc32_le(const uint8_t *p, int n);
// UAE stores the CRC high byte first; contract 6, firmware 2: in the order of the line.  Turned here, so that UAE's memory has it the contract's way.
static inline uae_u32 get_crc32(void *p, int n) { return __builtin_bswap32(~crc32_le((uint8_t *)p, n)); }
void rethink_a2065(void);
