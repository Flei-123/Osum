/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_HRTIMER_H
#define LKPI_LINUX_HRTIMER_H
#include <linux/types.h>
#include <linux/ktime.h>
#include <linux/timer.h>
#define CLOCK_REALTIME 0
#define CLOCK_MONOTONIC 1
#define CLOCK_BOOTTIME 7
enum hrtimer_mode {
	HRTIMER_MODE_ABS = 0x00,
	HRTIMER_MODE_REL = 0x01,
	HRTIMER_MODE_PINNED = 0x02,
	HRTIMER_MODE_SOFT = 0x04,
	HRTIMER_MODE_HARD = 0x08,
	HRTIMER_MODE_ABS_PINNED = 0x02,
	HRTIMER_MODE_REL_PINNED = 0x03,
};
enum hrtimer_restart { HRTIMER_NORESTART, HRTIMER_RESTART };
struct hrtimer {
	struct { ktime_t expires; } node;
	enum hrtimer_restart (*function)(struct hrtimer *timer);
	ktime_t expires;
	int clock_id;
	int mode;
	struct timer_list tick; /* the jiffy-wheel timer that carries it (drmrt/hrtimer.c) */
	bool running;
};
void hrtimer_init(struct hrtimer *timer, int clock_id, enum hrtimer_mode mode);
void hrtimer_start(struct hrtimer *timer, ktime_t tim, enum hrtimer_mode mode);
void hrtimer_start_range_ns(struct hrtimer *timer, ktime_t tim, u64 delta_ns, const enum hrtimer_mode mode);
int hrtimer_cancel(struct hrtimer *timer);
int hrtimer_try_to_cancel(struct hrtimer *timer);
int hrtimer_active(const struct hrtimer *timer);
u64 hrtimer_forward(struct hrtimer *timer, ktime_t now, ktime_t interval);
static inline u64 hrtimer_forward_now(struct hrtimer *timer, ktime_t interval) { return hrtimer_forward(timer, ktime_get(), interval); }
static inline void hrtimer_add_expires_ns(struct hrtimer *timer, u64 ns) { timer->node.expires += (ktime_t)ns; }
#endif
