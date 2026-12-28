/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_MATH64_H
#define LKPI_LINUX_MATH64_H
#include <linux/types.h>
#define div_u64(a, b) ((u64)(a) / (u32)(b))
#define div64_u64(a, b) ((u64)(a) / (u64)(b))
#define div64_ul(a, b) ((u64)(a) / (unsigned long)(b))
#define div_s64(a, b) ((s64)(a) / (s32)(b))
#define div64_s64(a, b) ((s64)(a) / (s64)(b))
static inline u64 div_u64_rem(u64 dividend, u32 divisor, u32 *remainder)
{
	*remainder = dividend % divisor;
	return dividend / divisor;
}
static inline u64 mul_u32_u32(u32 a, u32 b) { return (u64)a * b; }
static inline u64 div64_u64_rem(u64 dividend, u64 divisor, u64 *remainder) { *remainder = dividend % divisor; return dividend / divisor; }
#define do_div(n, base) ({ u32 _r = (u64)(n) % (u32)(base); (n) = (u64)(n) / (u32)(base); _r; })
#define mul_u64_u64_div_u64(a, b, c) ((u64)(((unsigned __int128)(a) * (b)) / (c)))
#define mul_u64_u32_div(a, mul, div) ((u64)(((unsigned __int128)(a) * (mul)) / (div)))
static inline u64 mul_u64_u32_shr(u64 a, u32 mul, unsigned int shift) { return (u64)(((unsigned __int128)a * mul) >> shift); }
#endif
