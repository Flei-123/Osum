// SPDX-License-Identifier: GPL-2.0-only
// The k_gc_* part of the module ABI for the host harness: buffers are table slots, errnos are positive like the kernel's.
#include "fake_gc.h"

typedef unsigned long long u64;

#define POSITIVE_ENOENT 2ULL
#define POSITIVE_ENOMEM 12ULL
#define POSITIVE_ENODEV 19ULL
#define SLOTS 16U
#define PAGE 4096ULL
#define OFFSET_BASE 0x100000000ULL
#define OFFSET_STRIDE 0x1000000ULL
#define ID_BASE 100ULL

static struct {
	enum fake_gc_mode mode;
	u64 client[SLOTS]; /* 0 = free slot; slot 0 stays unused so that no handle is 0 */
	u64 backend_tag;
} core;

void fake_gc_reset(enum fake_gc_mode mode)
{
	unsigned int slot;

	core.mode = mode;
	core.backend_tag = 0;
	for (slot = 0; slot < SLOTS; slot++)
		core.client[slot] = 0;
}

u64 fake_gc_live_buffers(void)
{
	unsigned int slot;
	u64 live = 0;

	for (slot = 0; slot < SLOTS; slot++)
		live += core.client[slot] != 0;
	return live;
}

int fake_gc_backend_registered(void)
{
	return core.backend_tag != 0;
}

static int owns(u64 client, u64 handle)
{
	return handle && handle < SLOTS && client && core.client[handle] == client;
}

u64 k_gc_gem_create(u64 state, u64 client, u64 size, u64 placement, u64 *handle, u64 *id)
{
	u64 slot = 1;

	(void)state;
	(void)placement;
	if (core.mode == FAKE_GC_ABSENT)
		return POSITIVE_ENODEV;
	while (slot < SLOTS && core.client[slot])
		slot++;
	if (slot == SLOTS || !size || size % PAGE)
		return POSITIVE_ENOMEM;
	core.client[slot] = client;
	*handle = slot;
	*id = ID_BASE + slot;
	return 0;
}

u64 k_gc_gem_close(u64 state, u64 client, u64 handle)
{
	(void)state;
	if (!owns(client, handle))
		return POSITIVE_ENOENT;
	core.client[handle] = 0;
	return 0;
}

u64 k_gc_gem_mmap_offset(u64 client, u64 handle, u64 *offset)
{
	if (!owns(client, handle))
		return POSITIVE_ENOENT;
	*offset = OFFSET_BASE + handle * OFFSET_STRIDE;
	return 0;
}

u64 k_gc_register(const struct osum_gc_backend *backend)
{
	if (core.mode != FAKE_GC_ACCEPTS || core.backend_tag)
		return 0;
	core.backend_tag = backend->tag;
	return 1;
}

void k_gc_unregister(u64 tag)
{
	if (core.backend_tag == tag)
		core.backend_tag = 0;
}

/* The host submits no jobs: a run hook that asks for one gets the kernel's answer for an unknown job. */
u64 k_gc_job_cmd(u64 state, u64 job, u64 *cmd_va, u64 *dwords)
{
	(void)state;
	(void)job;
	(void)cmd_va;
	(void)dwords;
	return POSITIVE_ENOENT;
}

u64 k_gc_va_ptr(u64 state, u64 job, u64 va)
{
	(void)state;
	(void)job;
	(void)va;
	return 0;
}
