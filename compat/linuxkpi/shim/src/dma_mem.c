#include "lkpi_common.h"
#include <linux/dma-mapping.h>
#include <linux/mm.h>

void *dma_alloc_coherent(struct device *dev, size_t size, dma_addr_t *handle, gfp_t gfp)
{
	void *ptr;

	(void)dev;
	(void)gfp;
	ptr = lkpi_alloc_aligned(size, PAGE_SIZE);
	if (!ptr)
		return NULL;
	*handle = (dma_addr_t)(unsigned long)ptr;
	return ptr;
}

void dma_free_coherent(struct device *dev, size_t size, void *cpu_addr, dma_addr_t handle)
{
	(void)dev;
	(void)size;
	(void)handle;
	kfree(cpu_addr);
}

/* x86 DMA is cache-coherent and the heap is write-back mapped: DMA_ATTR_WRITE_COMBINE only changes the CPU's view in Linux,
 * so ignoring it is correct, just not as fast for large streaming writes. */
void *dma_alloc_attrs(struct device *dev, size_t size, dma_addr_t *handle, gfp_t gfp, unsigned long attrs)
{
	(void)attrs;
	return dma_alloc_coherent(dev, size, handle, gfp);
}

void dma_free_attrs(struct device *dev, size_t size, void *cpu_addr, dma_addr_t handle, unsigned long attrs)
{
	(void)attrs;
	dma_free_coherent(dev, size, cpu_addr, handle);
}

/* No IOMMU in front of the devices: a peer's MMIO resource is reached at its physical address. */
dma_addr_t dma_map_resource(struct device *dev, phys_addr_t phys_addr, size_t size, enum dma_data_direction dir,
			    unsigned long attrs)
{
	(void)dev;
	(void)size;
	(void)dir;
	(void)attrs;
	return (dma_addr_t)phys_addr;
}

void dma_unmap_resource(struct device *dev, dma_addr_t addr, size_t size, enum dma_data_direction dir,
			unsigned long attrs)
{
	(void)dev;
	(void)addr;
	(void)size;
	(void)dir;
	(void)attrs;
}

dma_addr_t dma_map_single(struct device *dev, void *ptr, size_t size, enum dma_data_direction dir)
{
	(void)dev;
	(void)size;
	(void)dir;
	return (dma_addr_t)(unsigned long)ptr;
}

void dma_unmap_single(struct device *dev, dma_addr_t addr, size_t size, enum dma_data_direction dir)
{
	(void)dev;
	(void)addr;
	(void)size;
	(void)dir;
}

dma_addr_t dma_map_page_attrs(struct device *dev, struct page *page, size_t offset, size_t size,
			      enum dma_data_direction dir, unsigned long attrs)
{
	(void)attrs;
	return dma_map_single(dev, (u8 *)page_address(page) + offset, size, dir);
}

dma_addr_t dma_map_page(struct device *dev, struct page *page, size_t offset, size_t size,
			enum dma_data_direction dir)
{
	return dma_map_page_attrs(dev, page, offset, size, dir, 0);
}

void dma_unmap_page_attrs(struct device *dev, dma_addr_t addr, size_t size, enum dma_data_direction dir,
			  unsigned long attrs)
{
	(void)attrs;
	dma_unmap_single(dev, addr, size, dir);
}

void dma_unmap_page(struct device *dev, dma_addr_t addr, size_t size, enum dma_data_direction dir)
{
	dma_unmap_single(dev, addr, size, dir);
}

int dma_mapping_error(struct device *dev, dma_addr_t addr)
{
	(void)dev;
	return addr == DMA_MAPPING_ERROR;
}

int dma_set_mask(struct device *dev, u64 mask)
{
	(void)dev;
	return mask ? 0 : -EIO;
}

/* Every device here reaches all of RAM (no IOMMU, no bounce buffers), so nothing is addressing-limited and segment sizes
 * are not enforced. */
bool dma_addressing_limited(struct device *dev)
{
	(void)dev;
	return false;
}

int dma_set_max_seg_size(struct device *dev, unsigned int size)
{
	(void)dev;
	(void)size;
	return 0;
}

int dma_set_coherent_mask(struct device *dev, u64 mask)
{
	return dma_set_mask(dev, mask);
}

int dma_set_mask_and_coherent(struct device *dev, u64 mask)
{
	return dma_set_mask(dev, mask);
}

void dma_sync_single_for_cpu(struct device *dev, dma_addr_t addr, size_t size, enum dma_data_direction dir)
{
	(void)dev;
	(void)addr;
	(void)size;
	(void)dir;
}

void dma_sync_single_for_device(struct device *dev, dma_addr_t addr, size_t size, enum dma_data_direction dir)
{
	dma_sync_single_for_cpu(dev, addr, size, dir);
}

static struct page *live_pages;

static void page_unlink(struct page *page)
{
	struct page **link;

	for (link = &live_pages; *link; link = &(*link)->next) {
		if (*link != page)
			continue;
		*link = page->next;
		return;
	}
}

struct page *lkpi_virt_to_page(const void *addr)
{
	unsigned long target = (unsigned long)addr;
	struct page *page;

	for (page = live_pages; page; page = page->next) {
		unsigned long base = (unsigned long)page->virtual;
		unsigned long span = PAGE_SIZE << page->order;

		if (target >= base && target < base + span)
			return page + ((target - base) >> PAGE_SHIFT);
	}
	return NULL;
}

struct page *virt_to_page(const void *addr)
{
	return lkpi_virt_to_page(addr);
}

phys_addr_t page_to_phys(const struct page *page)
{
	return page ? (phys_addr_t)(unsigned long)page->virtual : 0;
}

unsigned long page_to_pfn(const struct page *page)
{
	return (unsigned long)(page_to_phys(page) >> PAGE_SHIFT);
}

struct page *pfn_to_page(unsigned long pfn)
{
	return lkpi_virt_to_page((const void *)(pfn << PAGE_SHIFT));
}

struct page *nth_page(struct page *page, int n)
{
	return page ? page + n : NULL;
}

struct page *alloc_pages(gfp_t gfp, unsigned int order)
{
	unsigned int count = 1U << order;
	struct page *pages;
	void *buf;
	unsigned int i;

	(void)gfp;
	pages = kzalloc(count * sizeof(*pages), GFP_KERNEL);
	if (!pages)
		return NULL;
	buf = lkpi_alloc_aligned(PAGE_SIZE << order, PAGE_SIZE);
	if (!buf) {
		kfree(pages);
		return NULL;
	}
	for (i = 0; i < count; i++) {
		pages[i].virtual = (u8 *)buf + ((size_t)i << PAGE_SHIFT);
		pages[i].head = pages;
		pages[i].order = order;
		pages[i].refcount.counter = 1;
	}
	pages->next = live_pages;
	live_pages = pages;
	return pages;
}

struct page *alloc_pages_node(int nid, gfp_t gfp, unsigned int order)
{
	(void)nid;
	return alloc_pages(gfp, order);
}

unsigned long __get_free_page(gfp_t gfp)
{
	(void)gfp;
	return (unsigned long)lkpi_alloc_aligned(PAGE_SIZE, PAGE_SIZE);
}

void free_page(unsigned long addr)
{
	if (addr)
		kfree((void *)addr);
}

void __free_pages(struct page *page, unsigned int order)
{
	struct page *head;

	(void)order;
	if (!page)
		return;
	head = page->head ? page->head : page;
	if (--head->refcount.counter > 0)
		return;
	page_unlink(head);
	kfree(head->virtual);
	kfree(head);
}

void *page_address(const struct page *page)
{
	return page->virtual;
}

void get_page(struct page *page)
{
	struct page *head = (page && page->head) ? page->head : page;

	if (head)
		head->refcount.counter++;
}

void put_page(struct page *page)
{
	__free_pages(page, 0);
}

int page_count(struct page *page)
{
	struct page *head = (page && page->head) ? page->head : page;

	return head ? head->refcount.counter : 0;
}

int get_order(unsigned long size)
{
	int order = 0;

	while ((PAGE_SIZE << order) < size)
		order++;
	return order;
}
