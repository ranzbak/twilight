#include "hardware.h"
#include "net/net.h"

/* net/net.c has the real one; the host tests link without it */
__attribute__((weak)) int net_putc(int c)
{
	(void)c;
	return 0;
}

int putchar(int c)
{
	if (!net_putc(c))
		RS232(c);
	return(c);
}


int puts(const char *msg)
{
	int c;
	int result=0;
	// A byte loop (no newline appended, unlike ISO puts).
	while((c=(unsigned char)*msg++))
	{
		putchar(c);
		++result;
	}
	return(result);
}

