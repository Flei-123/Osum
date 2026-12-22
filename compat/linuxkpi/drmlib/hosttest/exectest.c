// SPDX-License-Identifier: GPL-2.0-only
// drm_exec.c (unmodified Linux) on the shim: locking a set of GEM objects under one ww ticket, the restart after a
// contention (unlock everything, take the contended lock first, lock the rest again) and duplicate handling.
#include <drm/drm_exec.h>
#include <drm/drm_gem.h>
#include <osum/drmrt.h>
#include "drmtest.h"

#define OBJECTS 3

static struct drm_gem_object objects[OBJECTS];
static int freed;

/* Stands in for the DRM core, which is not linked here (it runs in the gate gcbridge): the last drm_gem_object_put() ends in funcs->free. */
void drm_gem_object_free(struct kref *kref)
{
	struct drm_gem_object *obj = container_of(kref, struct drm_gem_object, refcount);

	obj->funcs->free(obj);
}

static void count_free(struct drm_gem_object *obj)
{
	(void)obj;
	freed++;
}

static const struct drm_gem_object_funcs counting_funcs = { .free = count_free };

static void new_objects(void)
{
	int i;

	for (i = 0; i < OBJECTS; i++) {
		memset(&objects[i], 0, sizeof(objects[i]));
		objects[i].resv = &objects[i]._resv;
		dma_resv_init(objects[i].resv);
		kref_init(&objects[i].refcount);
		objects[i].funcs = &counting_funcs;
	}
	freed = 0;
}

static struct ww_acquire_ctx rival;
static struct drm_gem_object *rival_holds;

static void rival_finishes(void)
{
	dma_resv_unlock(rival_holds->resv);
	ww_acquire_fini(&rival);
}

static int lock_all(struct drm_exec *exec, int *rounds)
{
	int i, ret = 0;

	*rounds = 0;
	drm_exec_until_all_locked(exec) {
		(*rounds)++;
		for (i = 0; i < OBJECTS; i++) {
			ret = drm_exec_lock_obj(exec, &objects[i]);
			drm_exec_retry_on_contention(exec);
			if (ret)
				return ret;
		}
	}
	return 0;
}

static void test_lock_set(void)
{
	struct drm_exec exec;
	int rounds, i;
	bool all_locked = true;

	new_objects();
	drm_exec_init(&exec, 0, OBJECTS);
	drmtest_check(lock_all(&exec, &rounds) == 0 && rounds == 1 && exec.num_objects == OBJECTS,
		      "drm_exec: three free objects lock in one round");
	for (i = 0; i < OBJECTS; i++)
		all_locked = all_locked && dma_resv_is_locked(objects[i].resv);
	drmtest_check(all_locked, "drm_exec: every object of the set is locked");
	drmtest_check(kref_read(&objects[0].refcount) == 2, "drm_exec: a locked object is referenced by the set");
	drm_exec_fini(&exec);
	all_locked = false;
	for (i = 0; i < OBJECTS; i++)
		all_locked = all_locked || dma_resv_is_locked(objects[i].resv);
	drmtest_check(!all_locked && kref_read(&objects[0].refcount) == 1, "drm_exec: fini unlocks the set and drops its references");
}

static void test_contention_restart(void)
{
	struct drm_exec exec;
	int rounds, i;
	bool all_locked = true;

	new_objects();
	/* A rival ticket taken before the exec one is older: the exec context holding lock 0 must give way at object 1. */
	ww_acquire_init(&rival, &reservation_ww_class);
	dma_resv_lock(objects[1].resv, &rival);
	rival_holds = &objects[1];
	drm_exec_init(&exec, 0, OBJECTS);
	lkpi_ww_wait_hook = rival_finishes;
	drmtest_check(lock_all(&exec, &rounds) == 0, "drm_exec: a contended set is locked after the restart");
	lkpi_ww_wait_hook = NULL;
	drmtest_check(rounds == 2, "drm_exec: the contention costs exactly one restart");
	for (i = 0; i < OBJECTS; i++)
		all_locked = all_locked && dma_resv_is_locked(objects[i].resv);
	drmtest_check(all_locked && exec.num_objects == OBJECTS, "drm_exec: the restart ends with the whole set locked once");
	drm_exec_fini(&exec);
	drmtest_check(!dma_resv_is_locked(objects[1].resv) && kref_read(&objects[1].refcount) == 1,
		      "drm_exec: the contended object is unlocked and released at fini");
}

static void test_duplicates(void)
{
	struct drm_exec strict, lenient;

	new_objects();
	drm_exec_init(&strict, 0, OBJECTS);
	drm_exec_until_all_locked(&strict) {
		drmtest_check(drm_exec_lock_obj(&strict, &objects[0]) == 0, "drm_exec: the first lock of an object succeeds");
		drmtest_check(drm_exec_lock_obj(&strict, &objects[0]) == -EALREADY, "drm_exec: a duplicate is -EALREADY by default");
	}
	drm_exec_fini(&strict);
	drm_exec_init(&lenient, DRM_EXEC_IGNORE_DUPLICATES, OBJECTS);
	drm_exec_until_all_locked(&lenient) {
		drm_exec_lock_obj(&lenient, &objects[0]);
		drmtest_check(drm_exec_lock_obj(&lenient, &objects[0]) == 0 && lenient.num_objects == 1,
			      "drm_exec: with IGNORE_DUPLICATES a duplicate is accepted and not listed twice");
	}
	drm_exec_fini(&lenient);
}

void test_exec(void)
{
	test_lock_set();
	test_contention_restart();
	test_duplicates();
}
