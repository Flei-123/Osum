// SPDX-License-Identifier: GPL-2.0-only
// Tests for multi-order page arrays (dma_mem.c), folios/batches (mm_pages.c), shmem backing (shmem.c) and vmap/mmu_notifier (vmap.c).
#include <linux/file.h>
#include <linux/mm.h>
#include <linux/mmu_notifier.h>
#include <linux/pagemap.h>
#include <linux/shmem_fs.h>
#include <linux/string.h>
#include <linux/vmalloc.h>
#include "drmtest.h"

void test_mm(void)
{
	struct page *head = alloc_pages(GFP_KERNEL, 2);
	struct page *sub;
	struct folio *f;
	struct folio_batch fb;
	struct file *sh;
	struct page *p0, *p1, *p0b;
	struct page *vec[2];
	void *vm;
	char buf[8] = { 0 };
	struct mmu_interval_notifier mn;
	unsigned long seq;

	drmtest_check(head != NULL, "alloc_pages order 2 succeeds");
	sub = nth_page(head, 3);
	drmtest_check(page_address(sub) == (u8 *)page_address(head) + 3 * PAGE_SIZE, "nth_page maps contiguous order-2 subpage");
	drmtest_check(virt_to_page((u8 *)page_address(sub) + 123) == sub, "virt_to_page resolves address inside subpage");
	drmtest_check(pfn_to_page(page_to_pfn(sub)) == sub, "pfn_to_page round-trips page_to_pfn");
	f = page_folio(sub);
	drmtest_check(f == (struct folio *)head && folio_nr_pages(f) == 4, "page_folio returns head folio with 4 pages");
	memcpy_to_page(sub, 16, "hello", 5);
	memcpy_from_page(buf, sub, 16, 5);
	drmtest_check(memcmp(buf, "hello", 5) == 0, "memcpy_to/from_page round-trips bytes");
	folio_batch_init(&fb);
	folio_batch_add(&fb, f);
	drmtest_check(folio_batch_count(&fb) == 1, "folio_batch_add records folio");
	folio_batch_release(&fb);
	drmtest_check(folio_batch_count(&fb) == 0, "folio_batch_release empties batch and drops ref");

	sh = shmem_file_setup("gem-test", 3 * PAGE_SIZE, 0);
	drmtest_check(!IS_ERR(sh), "shmem_file_setup creates backing file");
	p0 = shmem_read_mapping_page_gfp(sh->f_mapping, 0, GFP_KERNEL);
	p1 = shmem_read_mapping_page_gfp(sh->f_mapping, 2, GFP_KERNEL);
	drmtest_check(!IS_ERR(p0) && !IS_ERR(p1) && p0 != p1, "shmem allocates distinct pages per index");
	memcpy_to_page(p0, 0, "ABCD", 4);
	p0b = shmem_read_mapping_page_gfp(sh->f_mapping, 0, GFP_KERNEL);
	drmtest_check(p0b == p0, "shmem returns cached page on second read");
	vec[0] = p0; vec[1] = p1;
	vm = vmap(vec, 2, VM_MAP, PAGE_KERNEL);
	drmtest_check(vm != NULL && memcmp(vm, "ABCD", 4) == 0, "vmap maps non-contiguous pages with contents");
	vunmap(vm);
	put_page(p0b);
	put_page(p0);
	put_page(p1);
	shmem_truncate_range(sh->f_inode, 0, PAGE_SIZE - 1);
	drmtest_check(find_lock_page(sh->f_mapping, 0) == NULL, "shmem range drop clears index 0");
	fput(sh);

	drmtest_check(mmu_interval_notifier_insert(&mn, NULL, 0x1000, 0x2000, NULL) == 0, "mmu_interval_notifier_insert succeeds");
	seq = mmu_interval_read_begin(&mn);
	drmtest_check(!mmu_interval_read_retry(&mn, seq), "mmu_interval_read_retry false before invalidation");
	mmu_interval_set_seq(&mn, seq + 2);
	drmtest_check(mmu_interval_read_retry(&mn, seq), "mmu_interval_read_retry true after set_seq");
	mmu_interval_notifier_remove(&mn);
}
