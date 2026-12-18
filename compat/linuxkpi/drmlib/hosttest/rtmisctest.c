// SPDX-License-Identifier: GPL-2.0-only
// Our own small runtime of the DRM drivers (shim/drmrt/bitmap.c, notifier.c) against plain reference arithmetic: bit sets
// of odd sizes (so a tail bit that is touched shows), region allocation, and notifier chain order/stop/removal.
#include <linux/bitops.h>
#include <linux/bitmap.h>
#include <linux/notifier.h>
#include <linux/rcupdate.h>
#include <linux/srcu.h>
#include "drmtest.h"

#define BITS 130 /* two words and a 2-bit tail: the sizes where mask bugs show */
#define WORDS BITS_TO_LONGS(BITS)

static void fill_pattern(unsigned long *map, unsigned int step)
{
	unsigned int bit;

	for (bit = 0; bit < WORDS * BITS_PER_LONG; bit++)
		__assign_bit(bit, map, bit < BITS && bit % step == 0);
}

static void test_bitmap_sets(void)
{
	unsigned long a[WORDS], b[WORDS], r[WORDS], odd[WORDS] = { 0 };
	unsigned int bit, expect;

	fill_pattern(a, 3);
	fill_pattern(b, 6);
	drmtest_check(bitmap_weight(a, BITS) == 44, "bitmap_weight counts every third bit of 130 (44)");
	drmtest_check(bitmap_weight(a, 129) == 43, "bitmap_weight stops at nbits (bit 129 is not counted)");
	drmtest_check(bitmap_subset(b, a, BITS) && !bitmap_subset(a, b, BITS), "bitmap_subset: every sixth bit is inside every third");
	__assign_bit(1, odd, true);
	drmtest_check(bitmap_intersects(a, b, BITS) && !bitmap_intersects(a, odd, BITS), "bitmap_intersects: common bit 0, none with bit 1 alone");
	r[0] = r[1] = r[2] = ~0UL;
	drmtest_check(bitmap_andnot(r, a, b, BITS), "bitmap_andnot reports a non-empty result");
	for (bit = 0, expect = 0; bit < BITS; bit++)
		expect += !!(r[BIT_WORD(bit)] & BIT_MASK(bit)) == (bit % 3 == 0 && bit % 6 != 0);
	drmtest_check(expect == BITS, "bitmap_andnot = a without b, bit by bit");
	drmtest_check(!bitmap_andnot(r, b, a, BITS) && bitmap_weight(r, BITS) == 0, "bitmap_andnot of a subset is empty and says so");
	bitmap_shift_right(r, a, 5, BITS);
	for (bit = 0, expect = 0; bit < BITS; bit++)
		expect += !!(r[BIT_WORD(bit)] & BIT_MASK(bit)) == (bit + 5 < BITS && (bit + 5) % 3 == 0);
	drmtest_check(expect == BITS, "bitmap_shift_right moves every bit down by the shift");
	bitmap_shift_right(r, r, 1, BITS);
	drmtest_check(!!(r[0] & BIT_MASK(0)) == ((1 + 5) % 3 == 0), "bitmap_shift_right works in place");
}

static void test_bitmap_regions(void)
{
	unsigned long map[1] = { 0 };
	u32 words[3] = { 0xffffffffu, 0x1u, 0 };
	unsigned long from32[2] = { ~0UL, ~0UL };
	int p0, p1, p2;

	p0 = bitmap_find_free_region(map, 16, 2);
	p1 = bitmap_find_free_region(map, 16, 2);
	drmtest_check(p0 == 0 && p1 == 4 && map[0] == 0xffUL, "bitmap_find_free_region hands out aligned 4-bit regions in order");
	bitmap_release_region(map, 0, 2);
	p2 = bitmap_find_free_region(map, 16, 1);
	drmtest_check(p2 == 0 && map[0] == 0xf3UL, "a released region is found again, smaller order fits its start");
	map[0] = 0xffffUL;
	drmtest_check(bitmap_find_free_region(map, 16, 0) == -ENOMEM, "a full bitmap reports -ENOMEM");
	map[0] = 0x1UL;
	drmtest_check(bitmap_find_free_region(map, 6, 3) == -ENOMEM, "a region that does not fit before nbits is refused");
	bitmap_from_arr32(from32, words, 70);
	drmtest_check(from32[0] == 0x1ffffffffUL && (from32[1] & 0x3fUL) == 0, "bitmap_from_arr32 packs 32-bit words low to high");
	drmtest_check(from32[1] == (~0UL & ~0x3fUL), "bitmap_from_arr32 leaves the bits above nbits alone");
}

static int trace[8], trace_len;

static int mark_a(struct notifier_block *nb, unsigned long val, void *data) { (void)nb; (void)data; trace[trace_len++] = 10 + (int)val; return NOTIFY_OK; }
static int mark_b(struct notifier_block *nb, unsigned long val, void *data) { (void)nb; (void)data; trace[trace_len++] = 20 + (int)val; return NOTIFY_OK; }
static int mark_stop(struct notifier_block *nb, unsigned long val, void *data) { (void)nb; (void)data; trace[trace_len++] = 30 + (int)val; return NOTIFY_STOP; }

static void test_notifier(void)
{
	struct atomic_notifier_head head = { .head = NULL };
	struct notifier_block a = { .notifier_call = mark_a, .priority = 0 };
	struct notifier_block b = { .notifier_call = mark_b, .priority = 5 };
	struct notifier_block s = { .notifier_call = mark_stop, .priority = 0 };
	struct notifier_block tail = { .notifier_call = mark_b, .priority = -5 };

	drmtest_check(atomic_notifier_call_chain(&head, 1, NULL) == NOTIFY_DONE, "an empty chain answers NOTIFY_DONE");
	drmtest_check(atomic_notifier_chain_register(&head, &a) == 0 && atomic_notifier_chain_register(&head, &b) == 0, "two blocks register");
	drmtest_check(atomic_notifier_chain_register(&head, &a) == -EEXIST, "a block registered twice is refused");
	trace_len = 0;
	atomic_notifier_call_chain(&head, 1, NULL);
	drmtest_check(trace_len == 2 && trace[0] == 21 && trace[1] == 11, "higher priority runs first");
	atomic_notifier_chain_register(&head, &s);
	atomic_notifier_chain_register(&head, &tail);
	trace_len = 0;
	drmtest_check(atomic_notifier_call_chain(&head, 2, NULL) == NOTIFY_STOP && trace_len == 3 && trace[2] == 32,
		      "equal priority keeps registration order (a before s); the block behind the stop never runs");
	trace_len = 0;
	atomic_notifier_chain_unregister(&head, &a);
	drmtest_check(atomic_notifier_call_chain(&head, 3, NULL) == NOTIFY_STOP && trace_len == 2 && trace[1] == 33,
		      "an unregistered block no longer runs, the stop ends the walk");
	drmtest_check(atomic_notifier_chain_unregister(&head, &a) == -ENOENT, "unregistering an unknown block says -ENOENT");
}

static int rcu_callbacks_run;

static void rcu_note(struct rcu_head *head)
{
	(void)head;
	rcu_callbacks_run++;
}

static void test_rcu_cookies(void)
{
	struct rcu_head head;
	struct srcu_struct srcu;
	unsigned long cookie = get_state_synchronize_rcu(), stale;

	drmtest_check(!poll_state_synchronize_rcu(cookie), "a grace period cookie is not complete before a grace period ran");
	synchronize_rcu();
	drmtest_check(poll_state_synchronize_rcu(cookie), "a cookie is complete once a grace period ran after it was taken");
	stale = cookie;
	rcu_callbacks_run = 0;
	call_rcu(&head, rcu_note);
	cond_synchronize_rcu(stale);
	drmtest_check(rcu_callbacks_run == 0, "cond_synchronize_rcu with a completed cookie waits for nothing");
	cond_synchronize_rcu(get_state_synchronize_rcu());
	drmtest_check(rcu_callbacks_run == 1, "cond_synchronize_rcu with a fresh cookie runs a grace period (and the queued callback)");
	call_rcu(&head, rcu_note);
	synchronize_rcu_expedited();
	drmtest_check(rcu_callbacks_run == 2, "synchronize_rcu_expedited is a full grace period");
	drmtest_check(init_srcu_struct(&srcu) == 0, "init_srcu_struct succeeds");
	cleanup_srcu_struct(&srcu);
}

void test_rtmisc(void)
{
	test_rcu_cookies();
	test_bitmap_sets();
	test_bitmap_regions();
	test_notifier();
}
