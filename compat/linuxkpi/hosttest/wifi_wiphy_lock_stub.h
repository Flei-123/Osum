/* SPDX-License-Identifier: GPL-2.0-only */
/* The harness has one flow, so the wiphy mutex can never be contended; lock.c itself is tested by tools/lkpiflow. */
#include <linux/mutex.h>

void __mutex_init(struct mutex *lock, const char *name, struct lock_class_key *key)
{
}

void mutex_lock(struct mutex *lock)
{
}

void mutex_unlock(struct mutex *lock)
{
}
