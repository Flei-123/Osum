/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PAGEMAP_H
#define LKPI_LINUX_PAGEMAP_H
#include <linux/mm.h>
#include <linux/fs.h>
#include <linux/highmem.h>
#include <linux/uaccess.h>
/* No page-cache address spaces in the shim: return the standard movable user allocation flags. */
gfp_t mapping_gfp_mask(struct address_space *mapping);
gfp_t mapping_gfp_constraint(struct address_space *mapping, gfp_t gfp_mask);
struct page *find_lock_page(struct address_space *mapping, unsigned long offset);
void mapping_set_gfp_mask(struct address_space *mapping, gfp_t mask);
void mapping_set_unevictable(struct address_space *mapping);
void mapping_clear_unevictable(struct address_space *mapping);
unsigned long invalidate_mapping_pages(struct address_space *mapping, unsigned long start, unsigned long end);
void release_pages(struct page **pages, int nr);
#endif
