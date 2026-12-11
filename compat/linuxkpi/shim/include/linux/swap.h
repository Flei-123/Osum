/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SWAP_H
#define LKPI_LINUX_SWAP_H
#include <linux/mm.h>
#include <linux/writeback.h>
/* Shrinker-facing memory counters: the shim has no swap, so everything reports "none". */
static inline unsigned long totalram_pages(void) { return 0; }
unsigned long get_nr_swap_pages(void);
#endif
