/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_HIGHMEM_H
#define LKPI_LINUX_HIGHMEM_H
#include <linux/mm.h>
/* x86_64 has no high memory: every page has a permanent kernel address. */
static inline void *kmap(struct page *page) { return page_address(page); }
static inline void kunmap(struct page *page) { (void)page; }
static inline void *kmap_local_page(struct page *page) { return page_address(page); }
static inline void kunmap_local(const void *addr) { (void)addr; }
static inline void *kmap_atomic(struct page *page) { return page_address(page); }
static inline void kunmap_atomic(const void *addr) { (void)addr; }
static inline void *kmap_local_page_prot(struct page *page, pgprot_t prot) { (void)prot; return page_address(page); }
static inline void clear_highpage(struct page *page) { clear_page(kmap_local_page(page)); }
static inline void copy_highpage(struct page *to, struct page *from) { copy_page(kmap_local_page(to), kmap_local_page(from)); }
#endif
