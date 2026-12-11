// SPDX-License-Identifier: GPL-2.0-only
// Bit search of the DRM libraries (xarray, idr, the display code). Plain loops: the shim has no word-at-a-time need yet.
#include <linux/bitops.h>

unsigned long find_next_bit(const unsigned long *addr, unsigned long size, unsigned long offset)
{
	for (; offset < size; offset++) {
		if (addr[BIT_WORD(offset)] & BIT_MASK(offset))
			return offset;
	}
	return size;
}

unsigned long find_next_zero_bit(const unsigned long *addr, unsigned long size, unsigned long offset)
{
	for (; offset < size; offset++) {
		if (!(addr[BIT_WORD(offset)] & BIT_MASK(offset)))
			return offset;
	}
	return size;
}
