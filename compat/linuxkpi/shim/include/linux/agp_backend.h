/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_AGP_BACKEND_H
#define LKPI_LINUX_AGP_BACKEND_H
#include <linux/types.h>
/* No AGP aperture on the target machines: only the types and prototypes TTM names. */
struct agp_bridge_data;
#define AGP_NORMAL_MEMORY 0
#define AGP_USER_TYPES (1 << 16)
#define AGP_USER_MEMORY (AGP_USER_TYPES)
#define AGP_USER_CACHED_MEMORY (AGP_USER_TYPES + 1)
struct agp_memory { struct agp_memory *next; struct agp_memory *prev; struct agp_bridge_data *bridge; struct page **pages; size_t page_count; int key; int num_scratch_pages; long pg_start; u32 type; u32 physical; bool is_bound; bool is_flushed; };
void agp_free_memory(struct agp_memory *mem);
struct agp_memory *agp_allocate_memory(struct agp_bridge_data *bridge, size_t page_count, u32 type);
int agp_bind_memory(struct agp_memory *mem, off_t pg_start);
int agp_unbind_memory(struct agp_memory *mem);
#endif
