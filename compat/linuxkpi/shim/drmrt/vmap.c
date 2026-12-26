// SPDX-License-Identifier: GPL-2.0-only
// Virtual mapping (vmap/vmap_pfn/vunmap), shrinker/OOM/purge registries, memory info, PAT page helpers,
// mmu_interval_notifier sequence tracking and user-VMA hooks for DRM drivers.
#include <asm/cacheflush.h>
#include <asm/set_memory.h>
#include <linux/errno.h>
#include <linux/file.h>
#include <linux/list.h>
#include <linux/mm.h>
#include <linux/mmu_notifier.h>
#include <linux/notifier.h>
#include <linux/overflow.h>
#include <linux/shrinker.h>
#include <linux/slab.h>
#include <linux/string.h>
#include <linux/vmalloc.h>
#include <linux/io.h>
#include <osum/cacheattr.h>
#include <osum/osum_if.h>

#define SHRINKER_MAX 16
#define OSUM_DEFAULT_RAM_PAGES (512UL * 1024 / 4)

static struct shrinker *shrinker_list[SHRINKER_MAX];
static BLOCKING_NOTIFIER_HEAD(oom_chain);
static BLOCKING_NOTIFIER_HEAD(vmap_purge_chain);

static bool pages_contiguous(struct page **pages, unsigned int count)
{
	unsigned long base = (unsigned long)page_address(pages[0]);
	unsigned int i;

	for (i = 1; i < count; i++) {
		if ((unsigned long)page_address(pages[i]) != base + ((unsigned long)i << PAGE_SHIFT))
			return false;
	}
	return true;
}

u64 lkpi_cache_attr(pgprot_t prot)
{
	unsigned long bits = pgprot_val(prot) & _PAGE_CACHE_MASK;

	if (bits == (pgprot_val(pgprot_writecombine(prot)) & _PAGE_CACHE_MASK))
		return OSUM_IOREMAP_WC;
	return bits ? OSUM_IOREMAP_UC : OSUM_IOREMAP_WB;
}

/* Scattered pages the kernel shows as one range; frames[] = the physical address of every page. */
struct vmap_window {
	struct list_head link;
	unsigned long addr;
	unsigned int count;
	u64 frames[];
};

static LIST_HEAD(windows);

static struct vmap_window *window_of(const void *addr)
{
	struct vmap_window *w;

	list_for_each_entry(w, &windows, link) {
		if ((unsigned long)addr - w->addr < (unsigned long)w->count << PAGE_SHIFT)
			return w;
	}
	return NULL;
}

static void *map_frames(struct page **pages, unsigned int count, u64 attr)
{
	struct vmap_window *w = kvmalloc(struct_size(w, frames, count), GFP_KERNEL);
	unsigned int i;

	if (!w)
		return NULL;
	for (i = 0; i < count; i++)
		w->frames[i] = page_to_phys(pages[i]);
	w->addr = k_vmap(w->frames, count, attr);
	w->count = count;
	if (!w->addr) {
		_printk("lkpi: vmap of %u pages refused by the kernel\n", count);
		kvfree(w);
		return NULL;
	}
	list_add(&w->link, &windows);
	return (void *)w->addr;
}

/* The mapping shows the pages themselves: what the CPU writes through it is what the device reads. */
void *vmap(struct page **pages, unsigned int count, unsigned long flags, pgprot_t prot)
{
	u64 attr = lkpi_cache_attr(prot);

	if (!pages || !count)
		return NULL;
	/* Would hand the page references to vfree(), which knows the heap only. */
	if (flags & VM_MAP_PUT_PAGES)
		return NULL;
	if (attr == OSUM_IOREMAP_WB && pages_contiguous(pages, count))
		return page_address(pages[0]);
	return map_frames(pages, count, attr);
}

/* Device memory without struct pages (stolen memory behind the aperture). ioremap needs it in one piece. */
void *vmap_pfn(unsigned long *pfns, unsigned int count, pgprot_t prot)
{
	unsigned long size = (unsigned long)count << PAGE_SHIFT;
	unsigned int i;

	if (!pfns || !count)
		return NULL;
	for (i = 1; i < count; i++) {
		if (pfns[i] != pfns[0] + i)
			return NULL;
	}
	if (lkpi_cache_attr(prot) == OSUM_IOREMAP_WC)
		return (void __force *)ioremap_wc(PFN_PHYS(pfns[0]), size);
	return (void __force *)ioremap(PFN_PHYS(pfns[0]), size);
}

/* False for contiguous pages (handed out at their own address) and ioremap windows (they stay until the next boot). */
bool is_vmalloc_addr(const void *addr)
{
	return window_of(addr) != NULL;
}

struct page *vmalloc_to_page(const void *addr)
{
	struct vmap_window *w = window_of(addr);

	return w ? pfn_to_page(PHYS_PFN(w->frames[((unsigned long)addr - w->addr) >> PAGE_SHIFT])) : NULL;
}

void vunmap(const void *addr)
{
	struct vmap_window *w = window_of(addr);

	if (!w)
		return;
	k_vunmap(w->addr);
	list_del(&w->link);
	kvfree(w);
}

struct shrinker *shrinker_alloc(unsigned int flags, const char *fmt, ...)
{
	struct shrinker *s = kzalloc(sizeof(*s), GFP_KERNEL);

	(void)fmt;
	if (!s)
		return NULL;
	s->flags = flags;
	s->seeks = DEFAULT_SEEKS;
	return s;
}

void shrinker_register(struct shrinker *shrinker)
{
	unsigned int i;

	if (!shrinker)
		return;
	for (i = 0; i < SHRINKER_MAX; i++) {
		if (!shrinker_list[i]) {
			shrinker_list[i] = shrinker;
			return;
		}
	}
}

void shrinker_free(struct shrinker *shrinker)
{
	unsigned int i;

	if (!shrinker)
		return;
	for (i = 0; i < SHRINKER_MAX; i++) {
		if (shrinker_list[i] == shrinker)
			shrinker_list[i] = NULL;
	}
	kfree(shrinker);
}

int register_oom_notifier(struct notifier_block *nb)
{
	return blocking_notifier_chain_register(&oom_chain, nb);
}

int unregister_oom_notifier(struct notifier_block *nb)
{
	return blocking_notifier_chain_unregister(&oom_chain, nb);
}

int register_vmap_purge_notifier(struct notifier_block *nb)
{
	return blocking_notifier_chain_register(&vmap_purge_chain, nb);
}

int unregister_vmap_purge_notifier(struct notifier_block *nb)
{
	return blocking_notifier_chain_unregister(&vmap_purge_chain, nb);
}

unsigned long totalram_pages(void)
{
	return OSUM_DEFAULT_RAM_PAGES;
}

void si_meminfo(struct sysinfo *val)
{
	if (!val)
		return;
	memset(val, 0, sizeof(*val));
	val->totalram = OSUM_DEFAULT_RAM_PAGES;
	val->freeram = OSUM_DEFAULT_RAM_PAGES / 2;
	val->mem_unit = PAGE_SIZE;
}

long get_nr_swap_pages(void)
{
	return 0;
}

static void flush_page_lines(struct page *page)
{
	u8 *p = page_address(page);
	unsigned int off;

	if (!p)
		return;
	for (off = 0; off < PAGE_SIZE; off += 64)
		clflushopt(p + off);
}

int set_pages_array_uc(struct page **pages, int addrinarray)
{
	int i;

	for (i = 0; i < addrinarray; i++)
		flush_page_lines(pages[i]);
	return 0;
}

int set_pages_array_wc(struct page **pages, int addrinarray)
{
	return set_pages_array_uc(pages, addrinarray);
}

int set_pages_wb(struct page *page, int numpages)
{
	(void)page;
	(void)numpages;
	return 0;
}

pgprot_t vm_get_page_prot(unsigned long vm_flags)
{
	unsigned long bits = _PAGE_PRESENT;

	if (vm_flags & VM_WRITE)
		bits |= _PAGE_RW;
	return __pgprot(bits);
}

pte_t pfn_pte(unsigned long pfn, pgprot_t pgprot)
{
	pte_t pte = { .pte = (pfn << PAGE_SHIFT) | pgprot_val(pgprot) };

	return pte;
}

pte_t pte_mkspecial(pte_t pte)
{
	return pte;
}

void set_pte_at(struct mm_struct *mm, unsigned long addr, pte_t *ptep, pte_t pte)
{
	(void)mm;
	(void)addr;
	if (ptep)
		*ptep = pte;
}

void flush_cache_range(struct vm_area_struct *vma, unsigned long start, unsigned long end)
{
	(void)vma;
	(void)start;
	(void)end;
}

void zap_vma_ptes(struct vm_area_struct *vma, unsigned long address, unsigned long size)
{
	(void)vma; (void)address; (void)size;
}

struct vm_area_struct *find_vma(struct mm_struct *mm, unsigned long addr)
{
	(void)mm; (void)addr;
	return NULL;
}

struct vm_area_struct *vma_next(struct vma_iterator *vmi)
{
	(void)vmi;
	return NULL;
}

void vma_set_file(struct vm_area_struct *vma, struct file *file)
{
	if (!vma)
		return;
	if (file)
		get_file(file);
	if (vma->vm_file)
		fput(vma->vm_file);
	vma->vm_file = file;
}

unsigned long vm_mmap(struct file *file, unsigned long addr, unsigned long len, unsigned long prot, unsigned long flag, unsigned long offset)
{
	(void)file; (void)addr; (void)len; (void)prot; (void)flag; (void)offset;
	return (unsigned long)-EOPNOTSUPP;
}

int mmap_write_lock_killable(struct mm_struct *mm)
{
	(void)mm;
	return 0;
}

void mmap_write_unlock(struct mm_struct *mm)
{
	(void)mm;
}

int pin_user_pages_fast(unsigned long start, int nr_pages, unsigned int gup_flags, struct page **pages)
{
	(void)start; (void)nr_pages; (void)gup_flags; (void)pages;
	return -EOPNOTSUPP;
}

void unpin_user_pages(struct page **pages, unsigned long npages)
{
	unsigned long i;

	for (i = 0; i < npages; i++)
		put_page(pages[i]);
}

int mmu_interval_notifier_insert(struct mmu_interval_notifier *interval_sub, struct mm_struct *mm,
				 unsigned long start, unsigned long length, const struct mmu_interval_notifier_ops *ops)
{
	if (!interval_sub)
		return -EINVAL;
	interval_sub->mm = mm;
	interval_sub->ops = ops;
	interval_sub->interval_tree.start = start;
	interval_sub->interval_tree.last = length ? start + length - 1 : start;
	interval_sub->invalidate_seq = 1;
	return 0;
}

void mmu_interval_notifier_remove(struct mmu_interval_notifier *interval_sub)
{
	if (interval_sub)
		interval_sub->mm = NULL;
}

unsigned long mmu_interval_read_begin(struct mmu_interval_notifier *interval_sub)
{
	return interval_sub ? interval_sub->invalidate_seq : 0;
}

bool mmu_interval_read_retry(struct mmu_interval_notifier *interval_sub, unsigned long seq)
{
	return interval_sub ? interval_sub->invalidate_seq != seq : false;
}

void mmu_interval_set_seq(struct mmu_interval_notifier *interval_sub, unsigned long cur_seq)
{
	if (interval_sub)
		interval_sub->invalidate_seq = cur_seq;
}
