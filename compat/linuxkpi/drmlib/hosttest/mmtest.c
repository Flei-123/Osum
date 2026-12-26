// SPDX-License-Identifier: GPL-2.0-only
// Tests for multi-order page arrays (dma_mem.c), folios/batches (mm_pages.c), shmem backing (shmem.c) and vmap/mmu_notifier (vmap.c).
#include <linux/file.h>
#include <linux/mm.h>
#include <linux/mmu_notifier.h>
#include <linux/pagemap.h>
#include <linux/shmem_fs.h>
#include <linux/string.h>
#include <linux/vmalloc.h>
#include <linux/scatterlist.h>
#include <osum/osum_if.h>
#include "drmtest.h"

#define VMAP_BASE 0xFFFF80A300000000ULL
#define VMAP_MAX 4
#define IOREMAP_WC_MARK 0x40000000UL

static struct {
	u64 frames[VMAP_MAX];
	u64 count;
	u64 attr;
	u64 unmapped;
} kernel_map;

unsigned long long k_vmap(const unsigned long long *frames, unsigned long long count, unsigned long long attr)
{
	u64 i;

	if (count > VMAP_MAX)
		return 0;
	for (i = 0; i < count; i++)
		kernel_map.frames[i] = frames[i];
	kernel_map.count = count;
	kernel_map.attr = attr;
	return VMAP_BASE;
}

unsigned long long k_vunmap(unsigned long long addr)
{
	kernel_map.unmapped = addr;
	return 0;
}

void __iomem *ioremap(resource_size_t phys, unsigned long size)
{
	(void)size;
	return (void __iomem *)phys;
}

void __iomem *ioremap_wc(resource_size_t phys, unsigned long size)
{
	(void)size;
	return (void __iomem *)(phys + IOREMAP_WC_MARK);
}

static void vmap_pfn_cases(void)
{
	unsigned long pfns[3] = { 0x100, 0x101, 0x103 };

	drmtest_check(vmap_pfn(pfns, 2, pgprot_writecombine(PAGE_KERNEL_IO)) == (void *)(0x100000 + IOREMAP_WC_MARK),
		      "vmap_pfn maps device memory write-combined");
	drmtest_check(vmap_pfn(pfns, 3, PAGE_KERNEL_IO) == NULL, "vmap_pfn refuses scattered device memory");
}

/* i915 merges neighbouring frames of separate allocations into one entry (shmem_sg_alloc_table) and walks it page by page. */
static void merged_entry_case(void)
{
	struct page *a = alloc_pages(GFP_KERNEL, 0);
	struct page *b = alloc_pages(GFP_KERNEL, 0);
	struct sg_page_iter iter;
	struct sg_table table;
	struct page *seen[2] = { NULL, NULL };
	unsigned int n = 0;

	while (page_to_pfn(b) != page_to_pfn(a) + 1 && n++ < 16) {
		a = b;
		b = alloc_pages(GFP_KERNEL, 0);
	}
	drmtest_check(page_to_pfn(b) == page_to_pfn(a) + 1, "two allocations got neighbouring frames");
	sg_alloc_table(&table, 1, GFP_KERNEL);
	sg_set_page(table.sgl, a, 2 * PAGE_SIZE, 0);
	n = 0;
	for_each_sgtable_page(&table, &iter, 0) {
		if (n < 2)
			seen[n] = sg_page_iter_page(&iter);
		n++;
	}
	drmtest_check(n == 2 && seen[0] == a && seen[1] == b, "a merged scatterlist entry yields the page of each allocation");
	drmtest_check(nth_page(a, 1) == b, "nth_page crosses allocations");
	put_page(b);
	drmtest_check(pfn_to_page(page_to_pfn(a) + 1) == NULL, "a freed frame has no page");
	put_page(a);
	sg_free_table(&table);
}

static void vmap_cases(struct page *head)
{
	struct page *scattered[2] = { nth_page(head, 2), head };
	struct page *straight[2] = { head, nth_page(head, 1) };
	void *vm = vmap(scattered, 2, VM_MAP, PAGE_KERNEL);

	drmtest_check(vm == (void *)VMAP_BASE && kernel_map.count == 2 && kernel_map.attr == OSUM_IOREMAP_WB &&
		      kernel_map.frames[0] == page_to_phys(scattered[0]) && kernel_map.frames[1] == page_to_phys(head),
		      "vmap maps scattered pages themselves, in order, cached");
	vunmap(vm);
	drmtest_check(kernel_map.unmapped == VMAP_BASE, "vunmap gives a kernel mapping back");
	kernel_map.unmapped = 0;
	vm = vmap(straight, 2, VM_MAP, PAGE_KERNEL);
	drmtest_check(vm == page_address(head), "vmap of contiguous pages needs no mapping");
	vunmap(vm);
	drmtest_check(kernel_map.unmapped == 0, "vunmap leaves directly used pages alone");
	vm = vmap(straight, 2, VM_MAP, pgprot_writecombine(PAGE_KERNEL));
	drmtest_check(vm == (void *)VMAP_BASE && kernel_map.attr == OSUM_IOREMAP_WC, "a write-combined vmap is never the cached address");
	drmtest_check(vmap(straight, 2, VM_MAP_PUT_PAGES, PAGE_KERNEL) == NULL, "vmap refuses to take over page references");
}

void test_mm(void)
{
	struct page *head = alloc_pages(GFP_KERNEL, 2);
	struct page *sub;
	struct folio *f;
	struct folio_batch fb;
	struct file *sh;
	struct page *p0, *p1, *p0b;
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
	vmap_cases(head);
	vmap_pfn_cases();
	merged_entry_case();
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
