/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_UUID_H
#define LKPI_LINUX_UUID_H
#include <linux/types.h>
#define UUID_SIZE 16
#define UUID_STRING_LEN 36
#define GUID_INIT(a, b, c, d0, d1, d2, d3, d4, d5, d6, d7) \
	((guid_t){{ (a) & 0xff, ((a) >> 8) & 0xff, ((a) >> 16) & 0xff, ((a) >> 24) & 0xff, \
		    (b) & 0xff, ((b) >> 8) & 0xff, (c) & 0xff, ((c) >> 8) & 0xff, \
		    (d0), (d1), (d2), (d3), (d4), (d5), (d6), (d7) }})
#endif
