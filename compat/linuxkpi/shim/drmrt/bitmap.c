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

/* Bitmap helpers of the display and GT code (sseu masks, GuC id pools). Bit loops, not word masks: tail bits above nbits are
 * never read or written, which is the one rule the Linux versions go to length to keep. */
unsigned int bitmap_weight(const unsigned long *src, unsigned int nbits)
{
	unsigned int bit, count = 0;

	for (bit = 0; bit < nbits; bit++)
		count += !!(src[BIT_WORD(bit)] & BIT_MASK(bit));
	return count;
}

bool bitmap_andnot(unsigned long *dst, const unsigned long *src1, const unsigned long *src2, unsigned int nbits)
{
	unsigned int bit;
	bool any = false;

	for (bit = 0; bit < nbits; bit++) {
		bool set = (src1[BIT_WORD(bit)] & BIT_MASK(bit)) && !(src2[BIT_WORD(bit)] & BIT_MASK(bit));

		if (set)
			dst[BIT_WORD(bit)] |= BIT_MASK(bit);
		else
			dst[BIT_WORD(bit)] &= ~BIT_MASK(bit);
		any |= set;
	}
	return any;
}

bool bitmap_intersects(const unsigned long *src1, const unsigned long *src2, unsigned int nbits)
{
	unsigned int bit;

	for (bit = 0; bit < nbits; bit++)
		if ((src1[BIT_WORD(bit)] & src2[BIT_WORD(bit)]) & BIT_MASK(bit))
			return true;
	return false;
}

bool bitmap_subset(const unsigned long *src1, const unsigned long *src2, unsigned int nbits)
{
	unsigned int bit;

	for (bit = 0; bit < nbits; bit++)
		if ((src1[BIT_WORD(bit)] & ~src2[BIT_WORD(bit)]) & BIT_MASK(bit))
			return false;
	return true;
}

void bitmap_shift_right(unsigned long *dst, const unsigned long *src, unsigned int shift, unsigned int nbits)
{
	unsigned int bit;

	/* dst may alias src: walking upward only reads bits that are still unwritten. */
	for (bit = 0; bit < nbits; bit++) {
		bool set = bit + shift < nbits && (src[BIT_WORD(bit + shift)] & BIT_MASK(bit + shift));

		if (set)
			dst[BIT_WORD(bit)] |= BIT_MASK(bit);
		else
			dst[BIT_WORD(bit)] &= ~BIT_MASK(bit);
	}
}

void bitmap_from_arr32(unsigned long *bitmap, const u32 *buf, unsigned int nbits)
{
	unsigned int bit;

	for (bit = 0; bit < nbits; bit++) {
		if (buf[bit / 32] & (1U << (bit % 32)))
			bitmap[BIT_WORD(bit)] |= BIT_MASK(bit);
		else
			bitmap[BIT_WORD(bit)] &= ~BIT_MASK(bit);
	}
}

/* A region is 1 << order bits, aligned to its own size (Linux allocates power-of-two buddies the same way). */
int bitmap_find_free_region(unsigned long *bitmap, unsigned int bits, int order)
{
	unsigned int len = 1U << order, pos, bit;

	for (pos = 0; pos + len <= bits; pos += len) {
		for (bit = pos; bit < pos + len; bit++)
			if (bitmap[BIT_WORD(bit)] & BIT_MASK(bit))
				break;
		if (bit < pos + len)
			continue;
		for (bit = pos; bit < pos + len; bit++)
			bitmap[BIT_WORD(bit)] |= BIT_MASK(bit);
		return pos;
	}
	return -ENOMEM;
}

void bitmap_release_region(unsigned long *bitmap, unsigned int pos, int order)
{
	unsigned int bit;

	for (bit = pos; bit < pos + (1U << order); bit++)
		bitmap[BIT_WORD(bit)] &= ~BIT_MASK(bit);
}
