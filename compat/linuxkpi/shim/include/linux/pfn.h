/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PFN_H
#define LKPI_LINUX_PFN_H
#include <asm/page.h>
#define PFN_UP(x) (((x) + PAGE_SIZE - 1) >> PAGE_SHIFT)
#define PFN_DOWN(x) ((x) >> PAGE_SHIFT)
#endif
