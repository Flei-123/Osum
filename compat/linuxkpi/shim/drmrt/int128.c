// SPDX-License-Identifier: GPL-2.0-only
// Freestanding 128-bit integer division helpers (__udivti3, __divti3) that GCC emits for i915's 128-bit
// timestamp/frequency arithmetic (mul_u64_u64_div_u64, intel_gt_clock_utils.c, intel_rc6.c).
typedef unsigned __int128 u128;
typedef __int128 s128;

u128 __udivmodti4(u128 num, u128 den, u128 *rem_out)
{
	u128 quot = 0;
	u128 rem = 0;
	int bit;

	if (den == 0) {
		if (rem_out)
			*rem_out = 0;
		return 0;
	}
	if (num < den) {
		if (rem_out)
			*rem_out = num;
		return 0;
	}
	for (bit = 127; bit >= 0; bit--) {
		rem = (rem << 1) | ((num >> bit) & 1);
		if (rem >= den) {
			rem -= den;
			quot |= (u128)1 << bit;
		}
	}
	if (rem_out)
		*rem_out = rem;
	return quot;
}

u128 __udivti3(u128 num, u128 den)
{
	return __udivmodti4(num, den, (u128 *)0);
}

s128 __divti3(s128 num, s128 den)
{
	bool neg_num = num < 0;
	bool neg_den = den < 0;
	u128 unum = neg_num ? (u128)0 - (u128)num : (u128)num;
	u128 uden = neg_den ? (u128)0 - (u128)den : (u128)den;
	u128 quot = __udivmodti4(unum, uden, (u128 *)0);

	return (neg_num != neg_den) ? (s128)((u128)0 - quot) : (s128)quot;
}
