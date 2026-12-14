/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SCHED_MM_H
#define LKPI_LINUX_SCHED_MM_H
/* The shim has one sched.h; the allocation-context helpers a header such as xarray.h calls live here as no-ops. */
#include <linux/sched.h>
#include <linux/gfp.h>
/* No lockdep reclaim tracking in the shim: the might-sleep annotation has nothing to check. */
static inline void might_alloc(gfp_t gfp_mask) { (void)gfp_mask; }
static inline void fs_reclaim_acquire(gfp_t gfp_mask) { (void)gfp_mask; }
static inline void fs_reclaim_release(gfp_t gfp_mask) { (void)gfp_mask; }
/* The shim heap never reclaims, so there is no PF_MEMALLOC state to save; 0 is the "flag was clear" token Linux returns. */
static inline unsigned int memalloc_noreclaim_save(void) { return 0; }
static inline void memalloc_noreclaim_restore(unsigned int flags) { (void)flags; }
#endif
