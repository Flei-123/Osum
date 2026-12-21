/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ASM_CACHEFLUSH_H
#define LKPI_ASM_CACHEFLUSH_H
#include <linux/mm.h>
void clflushopt(volatile void *addr);
int wbinvd_on_all_cpus(void);
bool pat_enabled(void);
#endif
