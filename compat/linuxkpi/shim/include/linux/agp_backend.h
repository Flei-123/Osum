/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_AGP_BACKEND_H
#define LKPI_LINUX_AGP_BACKEND_H
#include <linux/types.h>
/* No AGP aperture on the target machines: only the types the TTM headers name. */
struct agp_bridge_data;
#define AGP_NORMAL_MEMORY 0
#define AGP_USER_TYPES (1 << 16)
#define AGP_USER_MEMORY (AGP_USER_TYPES)
#define AGP_USER_CACHED_MEMORY (AGP_USER_TYPES + 1)
struct agp_memory { struct agp_memory *next; struct agp_memory *prev; struct agp_bridge_data *bridge; struct page **pages; size_t page_count; int key; int num_scratch_pages; long pg_start; u32 type; u32 physical; bool is_bound; bool is_flushed; };
#endif
