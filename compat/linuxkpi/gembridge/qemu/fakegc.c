// SPDX-License-Identifier: GPL-2.0-only
/*
 * Fake DRM driver for the gcbridge QEMU gate (tools/drm/gcbridge.sh). It is no Linux driver and drives no hardware, but it
 * does what a real linuxkpi DRM driver does with the generic GPU core: it registers as the core's backend, owns a buffer
 * object through the GEM bridge, and executes jobs. The "engine" is the CPU running the same command stream as the native
 * refgpu (NOP, STORE, FILL, COPY, HANG, END), so the generic core's whole guest suite (tools/drm/t_gpucore.c) runs on it.
 */
#include <linux/module.h>
#include <linux/pci.h>
#include <osum/gembridge.h>
#include "../../shim/src/lkpi.h"

#define FAKE_VENDOR 0x4C4BULL	/* "LK": not an assigned PCI vendor id */
#define FAKE_DEVICE 1ULL
#define FAKE_VA_BITS 40ULL
#define FAKE_ENGINES 1ULL
#define FAKE_TAG 0x46414B45ULL	/* "FAKE": the registration is only revoked by its owner */
/* Owner id of the driver's own buffers; far above any file-descriptor client the core hands out. */
#define DRIVER_CLIENT 0x4C4BU
#define RING_BYTES 4096ULL
#define QEMU_VENDOR 0x1b36
#define PCI_TESTDEV_DEVICE 0x0005

/* gcuapi.fi STATUS_* */
#define GC_STATUS_DONE 0ULL
#define GC_STATUS_FAULT 1ULL
#define GC_STATUS_BAD_CMD 2ULL
#define GC_STATUS_HUNG 3ULL

#define OP_NOP 0x00U
#define OP_STORE 0x01U
#define OP_FILL 0x02U
#define OP_COPY 0x03U
#define OP_HANG 0x04U
#define OP_END 0x0FU
#define OPCODE_MASK 0xFFU
#define FILL_COUNT_MAX 1048576ULL
#define ADDR_HIGH_SHIFT 32

struct fake_job {
	u64 state;
	u64 job;
	u64 va;
	u64 end;
};

static struct lkpi_gem_dev gem;
static struct lkpi_gem *ring;

/* Next command dword; false past the end of the buffer or on an unbound address (a GPU page fault). */
static bool fetch(struct fake_job *j, u64 *out)
{
	u32 *p;

	if (j->va >= j->end)
		return false;
	p = (u32 *)k_gc_va_ptr(j->state, j->job, j->va);
	if (!p)
		return false;
	*out = *p;
	j->va += sizeof(u32);
	return true;
}

static bool fetch_addr(struct fake_job *j, u64 *out)
{
	u64 lo, hi;

	if (!fetch(j, &lo) || !fetch(j, &hi))
		return false;
	*out = lo | (hi << ADDR_HIGH_SHIFT);
	return true;
}

static bool store(struct fake_job *j, u64 va, u32 value)
{
	u32 *p = (u32 *)k_gc_va_ptr(j->state, j->job, va);

	if (!p)
		return false;
	*p = value;
	return true;
}

static u64 op_store(struct fake_job *j)
{
	u64 dst, value;

	if (!fetch_addr(j, &dst) || !fetch(j, &value) || !store(j, dst, (u32)value))
		return GC_STATUS_FAULT;
	return GC_STATUS_DONE;
}

static u64 op_fill(struct fake_job *j)
{
	u64 dst, count, value, i;

	if (!fetch_addr(j, &dst) || !fetch(j, &count) || !fetch(j, &value) || count > FILL_COUNT_MAX)
		return GC_STATUS_FAULT;
	for (i = 0; i < count; i++)
		if (!store(j, dst + i * sizeof(u32), (u32)value))
			return GC_STATUS_FAULT;
	return GC_STATUS_DONE;
}

static u64 op_copy(struct fake_job *j)
{
	u64 dst, src, count, i;
	u32 *from;

	if (!fetch_addr(j, &dst) || !fetch_addr(j, &src) || !fetch(j, &count) || count > FILL_COUNT_MAX)
		return GC_STATUS_FAULT;
	for (i = 0; i < count; i++) {
		from = (u32 *)k_gc_va_ptr(j->state, j->job, src + i * sizeof(u32));
		if (!from || !store(j, dst + i * sizeof(u32), *from))
			return GC_STATUS_FAULT;
	}
	return GC_STATUS_DONE;
}

/* One command after its header; HANG leaves the job running so the core's scheduler has to time it out and reset. */
static u64 step(struct fake_job *j, u64 opcode)
{
	switch (opcode) {
	case OP_NOP:
		return GC_STATUS_DONE;
	case OP_STORE:
		return op_store(j);
	case OP_FILL:
		return op_fill(j);
	case OP_COPY:
		return op_copy(j);
	case OP_HANG:
		return GC_STATUS_HUNG;
	default:
		return GC_STATUS_BAD_CMD;
	}
}

static u64 fake_run(u64 state, u64 job)
{
	struct fake_job j = { .state = state, .job = job };
	u64 dwords, head, status = GC_STATUS_DONE;

	if (k_gc_job_cmd(state, job, &j.va, &dwords))
		return GC_STATUS_FAULT;
	j.end = j.va + dwords * sizeof(u32);
	while (status == GC_STATUS_DONE && j.va < j.end) {
		if (!fetch(&j, &head))
			return GC_STATUS_FAULT;
		if ((head & OPCODE_MASK) == OP_END)
			break;
		status = step(&j, head & OPCODE_MASK);
	}
	_printk("lkpi: gc run job %llu status %llu\n", job, status);
	return status;
}

static u64 fake_reset(u64 state, u64 queue)
{
	(void)state;
	_printk("lkpi: gc reset queue %llu\n", queue);
	return 0;
}

static int fake_register(void)
{
	struct osum_gc_backend backend = {
		.run = (u64)(uintptr_t)fake_run,
		.reset = (u64)(uintptr_t)fake_reset,
		.vendor = FAKE_VENDOR,
		.device = FAKE_DEVICE,
		.va_bits = FAKE_VA_BITS,
		.engines = FAKE_ENGINES,
		.tag = FAKE_TAG,
	};

	return lkpi_gc_backend_register(&backend);
}

static int fakegc_probe(struct pci_dev *pdev, const struct pci_device_id *id)
{
	u64 offset = 0;
	int rc;

	rc = lkpi_gem_dev_init(&gem, &lkpi_gc_kernel_ops, (void *)lkpi_kernel_state());
	if (rc)
		return rc;
	rc = lkpi_gem_create(&gem, DRIVER_CLIENT, RING_BYTES, LKPI_GEM_PLACE_SYSTEM, &ring);
	if (rc)
		goto fail_dev;
	rc = lkpi_gem_mmap_offset(ring, &offset);
	if (rc)
		goto fail_ring;
	rc = fake_register();
	if (rc)
		goto fail_ring;
	/* Exercises k_ioremap_attr on a real BAR: the kernel logs the cache bits the window got (gate gcbridge). */
	_printk("lkpi: gc wc window %s\n", ioremap_wc(pci_resource_start(pdev, 0), pci_resource_len(pdev, 0)) ? "mapped" : "refused");
	_printk("lkpi: gc backend registered, ring bo handle %u id %llu offset %llx\n", ring->handle, ring->id, offset);
	return 0;
fail_ring:
	lkpi_gem_put(ring);
fail_dev:
	lkpi_gem_dev_exit(&gem);
	_printk("lkpi: gc backend registration failed %d\n", rc);
	return rc;
}

static void fakegc_remove(struct pci_dev *pdev)
{
	lkpi_gc_backend_unregister(FAKE_TAG);
	lkpi_gem_put(ring);
	_printk("lkpi: gc backend removed, %u buffers leaked\n", lkpi_gem_dev_exit(&gem));
}

static const struct pci_device_id fakegc_ids[] = {
	{ PCI_DEVICE(QEMU_VENDOR, PCI_TESTDEV_DEVICE) },
	{ 0 },
};

static struct pci_driver fakegc_pci = {
	.name = "fakegc",
	.id_table = fakegc_ids,
	.probe = fakegc_probe,
	.remove = fakegc_remove,
};

static int fakegc_init(void)
{
	return pci_register_driver(&fakegc_pci);
}

static void fakegc_exit(void)
{
	pci_unregister_driver(&fakegc_pci);
}

module_init(fakegc_init);
module_exit(fakegc_exit);
