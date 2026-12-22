/* SPDX-License-Identifier: GPL-2.0-only */
/* The pages a driver puts into one vm_area_struct, for a mapping the kernel makes (drmrt/map_capture.c). */
#ifndef OSUM_MAPCAPTURE_H
#define OSUM_MAPCAPTURE_H

struct vm_area_struct;

/* Runs the fault handler of `vma` for every page unless the mmap call already inserted them all. On success *phys is the
 * first of vma_pages(vma) contiguous pages; -EOPNOTSUPP for scattered pages, -EFAULT for a page the driver did not give. */
int lkpi_map_capture(struct vm_area_struct *vma, int (*mmap)(struct vm_area_struct *vma, void *arg), void *arg,
		     unsigned long long *phys);

#endif
