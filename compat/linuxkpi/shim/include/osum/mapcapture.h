/* SPDX-License-Identifier: GPL-2.0-only */
/* The pages a driver puts into one vm_area_struct, for a mapping the kernel makes (drmrt/map_capture.c). */
#ifndef OSUM_MAPCAPTURE_H
#define OSUM_MAPCAPTURE_H

#include <linux/types.h>

struct vm_area_struct;

/* Runs the mmap call, then the fault handler of `vma` for every page that call did not insert. `pages` is zeroed and has
 * vma_pages(vma) entries; on success each holds the physical address of that page. -EFAULT for a page the driver did not give. */
int lkpi_map_capture(struct vm_area_struct *vma, int (*mmap)(struct vm_area_struct *vma, void *arg), void *arg, u64 *pages);

#endif
