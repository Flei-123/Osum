// SPDX-License-Identifier: GPL-2.0-only
/* What the shim's formatter makes of the "%p" extensions a driver diagnoses itself with (gate lkpii915load). */
#include <linux/io.h>
#include <linux/kernel.h>
#include "format_report.h"

#define REPORT_BYTES 256

void format_report(void (*out)(const char *text))
{
	static const u64 phys = 0x4c000000ULL;
	static const u8 dpcd[] = { 0x14, 0x14, 0xc2, 0x41 };
	const struct resource res = { .start = 0x6000000000ULL, .end = 0x6000ffffffULL, .flags = IORESOURCE_MEM };
	char text[REPORT_BYTES];

	snprintf(text, sizeof(text), "harness: format pa=%pa pad=%pad res=%pR err=%pe hex=%*ph plain=%*phN end\n",
		 &phys, &phys, &res, (void *)(long)-ENOENT, 4, dpcd, 2, dpcd);
	out(text);
}
