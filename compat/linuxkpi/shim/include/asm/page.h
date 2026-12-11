/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ASM_PAGE_H
#define LKPI_ASM_PAGE_H
#include <linux/kernel.h>
/* PAGE_SIZE/PAGE_SHIFT/PAGE_ALIGN come from kernel.h; the rest of the page arithmetic lives here as in Linux. */
#define PAGE_MASK (~(PAGE_SIZE - 1))
#define PAGE_ALIGNED(addr) (((unsigned long)(addr) & (PAGE_SIZE - 1)) == 0)
#define offset_in_page(p) ((unsigned long)(p) & ~PAGE_MASK)
#define PHYS_PFN(x) ((unsigned long)((x) >> PAGE_SHIFT))
#define PFN_PHYS(x) ((phys_addr_t)(x) << PAGE_SHIFT)
#endif
