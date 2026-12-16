/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_MEMREMAP_H
#define LKPI_LINUX_MEMREMAP_H
/* Device-private memory (ZONE_DEVICE) does not exist in the shim; memremap() itself is in io.h. */
#include <linux/io.h>
enum memory_type {
	MEMORY_DEVICE_PRIVATE = 1,
	MEMORY_DEVICE_COHERENT,
	MEMORY_DEVICE_FS_DAX,
	MEMORY_DEVICE_GENERIC,
	MEMORY_DEVICE_PCI_P2PDMA,
};
struct dev_pagemap_ops;
struct dev_pagemap {
	enum memory_type type;
	unsigned int flags;
	unsigned long vmemmap_shift;
	const struct dev_pagemap_ops *ops;
	void *owner;
	int nr_range;
	struct resource range;
};
struct dev_pagemap_ops {
	void (*page_free)(struct page *page);
	vm_fault_t (*migrate_to_ram)(struct vm_fault *vmf);
	int (*memory_failure)(struct dev_pagemap *pgmap, unsigned long pfn,
			      unsigned long nr_pages, int mf_flags);
};
#endif
