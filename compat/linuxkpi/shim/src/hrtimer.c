// SPDX-License-Identifier: GPL-2.0-only
// High-resolution timers on top of the shim's jiffy timer wheel (src/sched.c). There is no timer interrupt with finer
// resolution on the polled stack, so an hrtimer fires at the first tick at or after its expiry (4 ms at HZ=250); the
// bookkeeping (expiry, forward, restart) follows kernel/time/hrtimer.c.
#include <linux/hrtimer.h>
#include <linux/ktime.h>
#include <linux/timekeeping.h>
#include <linux/math64.h>

#define HRTIMER_RESOLUTION_NS (NSEC_PER_SEC / HZ)

static void hrtimer_tick(struct timer_list *tick);

static unsigned long ns_to_jiffies_up(s64 ns)
{
	return ns <= 0 ? 0 : (unsigned long)DIV_ROUND_UP_ULL((u64)ns, HRTIMER_RESOLUTION_NS);
}

static void hrtimer_arm(struct hrtimer *timer)
{
	s64 left = timer->node.expires - ktime_get();

	timer->tick.function = hrtimer_tick;
	mod_timer(&timer->tick, jiffies + ns_to_jiffies_up(left));
}

static void hrtimer_tick(struct timer_list *tick)
{
	struct hrtimer *timer = container_of(tick, struct hrtimer, tick);
	enum hrtimer_restart again;

	/* A timer whose expiry lies in the future (restarted by its own callback or by hrtimer_forward) is re-armed, not run. */
	if (timer->node.expires > ktime_get() + HRTIMER_RESOLUTION_NS / 2 && !timer->running) {
		hrtimer_arm(timer);
		return;
	}
	timer->running = true;
	again = timer->function(timer);
	timer->running = false;
	if (again == HRTIMER_RESTART && !timer_pending(&timer->tick))
		hrtimer_arm(timer);
}

void hrtimer_init(struct hrtimer *timer, int clock_id, enum hrtimer_mode mode)
{
	memset(timer, 0, sizeof(*timer));
	INIT_LIST_HEAD(&timer->tick.entry);
	timer->clock_id = clock_id;
	timer->mode = mode;
}

void hrtimer_start_range_ns(struct hrtimer *timer, ktime_t tim, u64 delta_ns, const enum hrtimer_mode mode)
{
	(void)delta_ns; /* slack: a tick-aligned timer is always inside any slack the drivers ask for */
	timer->mode = mode;
	timer->node.expires = (mode & HRTIMER_MODE_REL) ? ktime_get() + tim : tim;
	timer->expires = timer->node.expires;
	hrtimer_arm(timer);
}

void hrtimer_start(struct hrtimer *timer, ktime_t tim, enum hrtimer_mode mode)
{
	hrtimer_start_range_ns(timer, tim, 0, mode);
}

int hrtimer_try_to_cancel(struct hrtimer *timer)
{
	if (timer->running)
		return -1; /* cancelled from its own callback: cannot be waited for */
	return del_timer(&timer->tick);
}

int hrtimer_cancel(struct hrtimer *timer)
{
	/* Nothing runs concurrently with the caller, so a timer that is not in its own callback is simply unqueued. */
	return del_timer(&timer->tick);
}

int hrtimer_active(const struct hrtimer *timer)
{
	return timer->running || timer_pending(&timer->tick);
}

u64 hrtimer_forward(struct hrtimer *timer, ktime_t now, ktime_t interval)
{
	s64 delta = now - timer->node.expires;
	u64 overruns;

	if (delta < 0)
		return 0;
	if (interval < HRTIMER_RESOLUTION_NS)
		interval = HRTIMER_RESOLUTION_NS;
	if (delta < interval) {
		timer->node.expires += interval;
		return 1;
	}
	overruns = div64_u64(delta, interval);
	timer->node.expires += interval * overruns;
	if (timer->node.expires > now)
		return overruns;
	timer->node.expires += interval;
	return overruns + 1;
}
