// SPDX-License-Identifier: GPL-2.0-only
// dma-fence.c (unmodified Linux) on the shim: the fence state machine against explicit expectations. A stand-in
// scheduler lets a test signal the fence "from another context" while the waiter sleeps.
#include <linux/dma-fence.h>
#include <linux/sched.h>
#include "drmtest.h"

static struct task_struct fake_task;
struct task_struct *current = &fake_task;
/* Run inside schedule_timeout(): what the other CPU would do while the waiter sleeps. */
static void (*on_sleep)(void);
static int pending_signals;

void drmtest_on_sleep(void (*fn)(void))
{
	on_sleep = fn;
}

long schedule_timeout(long timeout)
{
	if (on_sleep) {
		on_sleep();
		on_sleep = NULL;
		return timeout - 1;
	}
	return 0;
}

int signal_pending(struct task_struct *task)
{
	(void)task;
	return pending_signals;
}

int wake_up_state(struct task_struct *p, unsigned int state)
{
	(void)p;
	(void)state;
	return 1;
}

ktime_t ktime_get(void)
{
	static ktime_t now;

	return ++now;
}

void seq_printf(struct seq_file *m, const char *fmt, ...)
{
	(void)m;
	(void)fmt;
}

static int released;
static int enabled;
static DEFINE_SPINLOCK(fence_lock);

static const char *driver_name(struct dma_fence *f) { (void)f; return "drmlib"; }
static const char *timeline_name(struct dma_fence *f) { (void)f; return "test"; }
static bool enable_signaling(struct dma_fence *f) { (void)f; enabled++; return true; }
static void release_fence(struct dma_fence *f) { (void)f; released++; }

static const struct dma_fence_ops test_ops = {
	.get_driver_name = driver_name,
	.get_timeline_name = timeline_name,
	.enable_signaling = enable_signaling,
	.release = release_fence,
};

static struct dma_fence fence_a, fence_b;

static void new_fence(struct dma_fence *f, u64 context, u64 seqno)
{
	dma_fence_init(f, &test_ops, &fence_lock, context, seqno);
}

struct probe {
	struct dma_fence_cb cb;
	int fired;
	struct dma_fence *seen;
};

static void probe_fn(struct dma_fence *f, struct dma_fence_cb *cb)
{
	struct probe *p = container_of(cb, struct probe, cb);

	p->fired++;
	p->seen = f;
}

static void signal_a(void) { dma_fence_signal(&fence_a); }

static void test_signal_and_callbacks(void)
{
	struct probe early = { 0 }, late = { 0 }, removed = { 0 };

	new_fence(&fence_a, 1, 1);
	drmtest_check(!dma_fence_is_signaled(&fence_a), "fence: a new fence is not signaled");
	drmtest_check(dma_fence_add_callback(&fence_a, &early.cb, probe_fn) == 0 && !early.fired, "fence: a callback on a pending fence waits");
	drmtest_check(dma_fence_add_callback(&fence_a, &removed.cb, probe_fn) == 0 && enabled == 1,
		      "fence: signaling is enabled once, at the first callback");
	drmtest_check(dma_fence_remove_callback(&fence_a, &removed.cb), "fence: removing a pending callback reports it");
	drmtest_check(dma_fence_signal(&fence_a) == 0 && dma_fence_is_signaled(&fence_a), "fence: signal marks the fence signaled");
	drmtest_check(early.fired == 1 && early.seen == &fence_a, "fence: the pending callback ran once with its fence");
	drmtest_check(!removed.fired, "fence: a removed callback never runs");
	drmtest_check(dma_fence_signal(&fence_a) == -EINVAL, "fence: signaling twice is refused");
	drmtest_check(dma_fence_add_callback(&fence_a, &late.cb, probe_fn) == -ENOENT && !late.fired,
		      "fence: a callback on a signaled fence is refused and not run");
	drmtest_check(!dma_fence_remove_callback(&fence_a, &early.cb), "fence: a callback that already ran is not removable");
	dma_fence_put(&fence_a);
}

static void test_error_and_refcount(void)
{
	new_fence(&fence_b, 2, 1);
	drmtest_check(dma_fence_get_status(&fence_b) == 0, "fence: status of a pending fence is 0");
	dma_fence_set_error(&fence_b, -EIO);
	dma_fence_signal(&fence_b);
	drmtest_check(dma_fence_get_status(&fence_b) == -EIO, "fence: an error set before the signal is reported");
	released = 0;
	dma_fence_get(&fence_b);
	dma_fence_put(&fence_b);
	drmtest_check(!released, "fence: the release op waits for the last reference");
	dma_fence_put(&fence_b);
	drmtest_check(released == 1, "fence: the last put calls the release op once");
}

static void test_wait(void)
{
	new_fence(&fence_a, 3, 1);
	drmtest_check(dma_fence_wait_timeout(&fence_a, false, 0) == 0, "fence: a zero-timeout wait on a pending fence returns 0");
	drmtest_check(dma_fence_wait_timeout(&fence_a, false, 5) == 0, "fence: a wait nobody ends times out");
	drmtest_check(list_empty(&fence_a.cb_list), "fence: a timed-out wait leaves no callback behind");
	on_sleep = signal_a;
	drmtest_check(dma_fence_wait_timeout(&fence_a, false, 5) > 0, "fence: a signal during the wait ends it before the timeout");
	drmtest_check(dma_fence_wait_timeout(&fence_a, false, 5) > 0, "fence: waiting on a signaled fence returns at once");
	dma_fence_put(&fence_a);
}

static void test_context_and_order(void)
{
	u64 first = dma_fence_context_alloc(3), second = dma_fence_context_alloc(1);

	drmtest_check(second >= first + 3, "fence: contexts are handed out without overlap");
	new_fence(&fence_a, 7, 10);
	new_fence(&fence_b, 7, 11);
	drmtest_check(dma_fence_is_later(&fence_b, &fence_a) && !dma_fence_is_later(&fence_a, &fence_b),
		      "fence: seqno order inside one context");
	dma_fence_signal(&fence_a);
	dma_fence_signal(&fence_b);
	dma_fence_put(&fence_a);
	dma_fence_put(&fence_b);
}

void test_fence(void)
{
	test_signal_and_callbacks();
	test_error_and_refcount();
	test_wait();
	test_context_and_order();
}
