// Non-cryptographic generator (xorshift64 mixed with the clock) of the shared runtime: jitter, hash seeds and test data, never secrets.
#include "lkpi_common.h"
#include <linux/random.h>

#define PRNG_SEED 0x9E3779B97F4A7C15ULL

static u64 prng_state = PRNG_SEED;

static u64 prng_next(void)
{
	prng_state ^= prng_state << 13;
	prng_state ^= prng_state >> 7;
	prng_state ^= prng_state << 17;
	prng_state ^= lkpi_time_ns();
	return prng_state;
}

void get_random_bytes(void *buf, size_t len)
{
	u8 *out = buf;

	while (len--)
		*out++ = (u8)(prng_next() >> 24);
}

u32 get_random_u32(void)
{
	return (u32)(prng_next() >> 16);
}

u32 get_random_u32_inclusive(u32 floor, u32 ceil)
{
	return floor + get_random_u32() % (ceil - floor + 1);
}

u64 get_random_u64(void)
{
	return prng_next();
}

/* Uniform in [0, ceil) without modulo bias: the multiply-shift with rejection of drivers/char/random.c; ceil 0 means "any value". */
u32 get_random_u32_below(u32 ceil)
{
	u64 product;
	u32 bound;

	if (!ceil)
		return get_random_u32();
	product = (u64)ceil * get_random_u32();
	if ((u32)product < ceil) {
		bound = -ceil % ceil;
		while ((u32)product < bound)
			product = (u64)ceil * get_random_u32();
	}
	return product >> 32;
}
