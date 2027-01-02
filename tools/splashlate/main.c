// SPDX-License-Identifier: GPL-2.0-only
#include <stdio.h>
#include <stdlib.h>
unsigned long long splash_late_frame(void);
/* Firn's arithmetic checks call into the kernel's panic. */
void osum_panic(void)
{
	abort();
}
int main(void)
{
	unsigned long long bad = splash_late_frame();

	if (bad)
		printf("FAIL broken promises, mask %llu\n", bad);
	return bad != 0;
}
