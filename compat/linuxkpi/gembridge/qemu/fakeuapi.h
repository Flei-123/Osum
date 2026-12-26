/* SPDX-License-Identifier: GPL-2.0-only */
/* Driver ioctls of the test package lkpi-fakeuapi, shared with the ring-3 test tools/drm/t_drmfiles.c. Plain C types only:
 * each side encodes the numbers with its own DRM_IOWR (command = DRM_COMMAND_BASE + FAKEGC_NR_*). */
#ifndef FAKEUAPI_H
#define FAKEUAPI_H

#define FAKEGC_NR_GETPARAM 0
#define FAKEGC_NR_GEM_CREATE 1
#define FAKEGC_NR_GEM_MMAP_OFFSET 2
#define FAKEGC_NR_EVENT 3
#define FAKEGC_NR_FENCE 4
#define FAKEGC_NR_WAIT 5

#define FAKEGC_PARAM_VENDOR 1
#define FAKEGC_PARAM_PAGE_BUFFERS 2 /* page-backed buffers alive (handles and mappings hold them) */
#define FAKEGC_PARAM_PAGES_IN_ORDER 3 /* leading pages of the newest page-backed buffer whose first word is their index + 1 */
#define FAKEGC_VENDOR_VALUE 0x4C4B

/* Engine load the driver reports (/proc/gpu): a Kaby Lake GT2 whose render engine is busy every fourth nanosecond. */
#define FAKEGC_LOAD_DEVICE 0x5916
#define FAKEGC_LOAD_SHARE 4

#define FAKEGC_BO_CORE 0  /* storage in the generic core, as the fake GPU's own buffers */
#define FAKEGC_BO_PAGES 1 /* storage in the module's pages, mapped through vm_ops->fault like i915/shmem */

#define FAKEGC_EVENT_TYPE 0x46430001U

struct fakegc_getparam {
	unsigned int param;
	unsigned int pad;
	unsigned long long value; /* user pointer to an int, like drm_i915_getparam */
};

struct fakegc_gem_create {
	unsigned long long size;
	unsigned int kind;
	unsigned int handle;
};

struct fakegc_gem_map {
	unsigned int handle;
	unsigned int pad;
	unsigned long long offset;
};

/* Sends a DRM event to the calling file after delay_ms. */
struct fakegc_event_args {
	unsigned long long cookie;
	unsigned int delay_ms;
	unsigned int pad;
};

/* Gives the sync object a fence that signals after delay_ms. */
struct fakegc_fence_args {
	unsigned int syncobj;
	unsigned int delay_ms;
};

/* Waits for the fence of the sync object. attempts counts how often the driver was entered for this one call. */
struct fakegc_wait_args {
	unsigned int syncobj;
	unsigned int attempts;
	long long timeout_ns;
};

struct fakegc_uapi_event {
	unsigned int type;
	unsigned int length;
	unsigned long long cookie;
};

#endif
