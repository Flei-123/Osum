// SPDX-License-Identifier: GPL-2.0-only
// The HP hang of 25.12. replayed with the unmodified drm_modeset_lock.c: a blocking i915 commit holds every modeset
// lock, flushes its own modeset queue and waits for the vblank, while the hotplug poll item (queued on another
// workqueue) wants connection_mutex. The item must run after the commit dropped its locks and nothing may be damaged.
#include <drm/drm_modeset_lock.h>
#include <linux/completion.h>
#include <linux/jiffies.h>
#include <linux/mutex.h>
#include <linux/timer.h>
#include "flowtest.h"

#define VBLANK_TICKS 3UL

static struct mutex mode_config_mutex;
static struct drm_modeset_lock connection_mutex, crtc_mutex;
static struct workqueue_struct *unordered_wq, *modeset_wq;
static struct work_struct poll_init;
static struct completion flip_done;
static struct timer_list vblank;
static bool commit_owns_locks;
static unsigned int detects, detects_during_commit;

/* drm_helper_probe_detect() as i915_hpd_poll_init_work reaches it: take, back off on -EDEADLK, take again. */
static void detect_locked(void)
{
	struct drm_modeset_acquire_ctx ctx;
	int ret;

	drm_modeset_acquire_init(&ctx, 0);
retry:
	ret = drm_modeset_lock(&connection_mutex, &ctx);
	if (!ret)
		ret = drm_modeset_lock(&crtc_mutex, &ctx);
	if (ret == -EDEADLK) {
		drm_modeset_backoff(&ctx);
		goto retry;
	}
	detects++;
	detects_during_commit += commit_owns_locks;
	drm_modeset_drop_locks(&ctx);
	drm_modeset_acquire_fini(&ctx);
}

static void poll_init_work(struct work_struct *work)
{
	mutex_lock(&mode_config_mutex);
	detect_locked();
	mutex_unlock(&mode_config_mutex);
}

static void vblank_irq(struct timer_list *timer)
{
	complete(&flip_done);
}

static void setup(void)
{
	mutex_init(&mode_config_mutex);
	drm_modeset_lock_init(&connection_mutex);
	drm_modeset_lock_init(&crtc_mutex);
	unordered_wq = alloc_workqueue("unordered", 0, 0);
	modeset_wq = alloc_ordered_workqueue("modeset", 0);
	INIT_WORK(&poll_init, poll_init_work);
	init_completion(&flip_done);
	timer_setup(&vblank, vblank_irq, 0);
}

/* intel_atomic_commit(), blocking path, under the acquire context of drm_client_modeset_commit(). */
static void blocking_commit(bool flush_own_queue)
{
	struct drm_modeset_acquire_ctx ctx;
	unsigned long left;

	drm_modeset_acquire_init(&ctx, 0);
	flow_check(!drm_modeset_lock(&connection_mutex, &ctx) && !drm_modeset_lock(&crtc_mutex, &ctx),
		   "commit: takes the modeset locks");
	commit_owns_locks = true;
	queue_work(unordered_wq, &poll_init);
	if (flush_own_queue) {
		flush_workqueue(modeset_wq);
		flow_check(!detects, "commit: flushing the modeset queue runs no item of another queue");
	}
	reinit_completion(&flip_done);
	mod_timer(&vblank, jiffies + VBLANK_TICKS);
	left = wait_for_completion_timeout(&flip_done, HZ);
	flow_check(left > 0, "commit: the vblank wait ends in time");
	commit_owns_locks = false;
	drm_modeset_drop_locks(&ctx);
	drm_modeset_acquire_fini(&ctx);
}

static void run_commit(bool flush_own_queue)
{
	setup();
	blocking_commit(flush_own_queue);
	flush_work(&poll_init);
	flow_check(detects == 1, "commit: the poll item ran exactly once");
	flow_check(!detects_during_commit, "commit: the item detected only after the commit dropped its locks");
	flow_check(!drm_modeset_is_locked(&connection_mutex) && !drm_modeset_is_locked(&crtc_mutex) &&
			   !mutex_is_locked(&mode_config_mutex),
		   "commit: every lock is free at the end");
	flow_check(list_empty(&connection_mutex.head) && list_empty(&crtc_mutex.head), "commit: no lock is left on a context list");
	flow_check(!flow_take_warnings(), "commit: no WARN");
}

void case_commit_flush(void)
{
	run_commit(true);
}

void case_commit_wait(void)
{
	run_commit(false);
}
