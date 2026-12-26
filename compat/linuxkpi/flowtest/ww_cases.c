// SPDX-License-Identifier: GPL-2.0-only
// The wait-die rules of ww_mutex when the contexts live on different flows, and the fault instead of a return without
// the lock (ww_mutex_lock_slow() ignores errors, which is how the HP boot of 25.12. corrupted the modeset lock lists).
#include <linux/errno.h>
#include <linux/ww_mutex.h>
#include "flowtest.h"

static DEFINE_WW_CLASS(test_class);
static struct ww_mutex left, right;
static struct ww_acquire_ctx older, younger;
static struct work_struct rival;
static int rival_first, rival_second;

static void setup(work_func_t work)
{
	ww_mutex_init(&left, &test_class);
	ww_mutex_init(&right, &test_class);
	ww_acquire_init(&older, &test_class);
	ww_acquire_init(&younger, &test_class);
	INIT_WORK(&rival, work);
}

static void young_rival_work(struct work_struct *work)
{
	rival_first = ww_mutex_lock(&left, &younger);
	rival_second = ww_mutex_lock(&right, &younger);
	ww_mutex_unlock(&left);
}

void case_ww_younger_dies(void)
{
	setup(young_rival_work);
	ww_mutex_lock(&right, &older);
	schedule_work(&rival);
	flow_settle();
	flow_check(!rival_first && rival_second == -EDEADLK, "ww: a younger context that holds a lock dies instead of waiting");
	flow_check(!ww_mutex_is_locked(&left), "ww: the dead context backed off");
	ww_mutex_unlock(&right);
}

static void old_rival_work(struct work_struct *work)
{
	rival_first = ww_mutex_lock(&left, &older);
	rival_second = ww_mutex_lock(&right, &older);
	ww_mutex_unlock(&right);
	ww_mutex_unlock(&left);
}

/* The older item waits while it holds `left`; the younger module context that wants `left` then has to give way. */
void case_ww_older_waits(void)
{
	setup(old_rival_work);
	ww_mutex_lock(&right, &younger);
	schedule_work(&rival);
	flow_settle();
	flow_check(ww_mutex_is_locked(&left) && older.acquired == 1, "ww: the older context waits with its first lock");
	flow_check(ww_mutex_lock(&left, &younger) == -EDEADLK, "ww: the younger holder gets -EDEADLK");
	ww_mutex_unlock(&right);
	flow_settle();
	flow_check(!rival_first && !rival_second && !older.acquired && !ww_mutex_is_locked(&right),
		   "ww: the older context got both locks and released them");
}

static void lone_work(struct work_struct *work)
{
	ww_mutex_lock(&right, NULL);
	ww_mutex_lock(&left, NULL);
	ww_mutex_unlock(&left);
	ww_mutex_unlock(&right);
}

/* A context without other locks cannot back off any further: no error return may pretend it has the lock. */
void case_ww_cycle_halts(void)
{
	setup(lone_work);
	ww_mutex_lock(&left, NULL);
	schedule_work(&rival);
	flow_settle();
	ww_mutex_unlock(&left);
	ww_mutex_lock(&left, NULL);
	ww_mutex_lock(&right, NULL);
	flow_check(false, "ww: a lock that can never be taken must not return");
}
