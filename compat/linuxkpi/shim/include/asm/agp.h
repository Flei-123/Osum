/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ASM_AGP_H
#define LKPI_ASM_AGP_H
#include <asm/set_memory.h>
#define map_page_into_agp(page) set_pages_uc(page, 1)
#define unmap_page_from_agp(page) set_pages_wb(page, 1)
#define flush_agp_cache() __asm__ volatile("wbinvd" ::: "memory")
#endif
