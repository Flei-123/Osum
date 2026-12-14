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
	struct page *page;

	for (page = live_pages; page; page = page->next)
		if (page->virtual == addr)
			return page;
	return NULL;
}

struct page *alloc_pages(gfp_t gfp, unsigned int order)
{
	struct page *page;

	(void)gfp;
	page = kzalloc(sizeof(*page), GFP_KERNEL);
	if (!page)
		return NULL;
	page->virtual = lkpi_alloc_aligned(PAGE_SIZE << order, PAGE_SIZE);
	if (!page->virtual) {
		kfree(page);
		return NULL;
	}
	page->refcount.counter = 1;
	page->next = live_pages;
	live_pages = page;
	return page;
}

void __free_pages(struct page *page, unsigned int order)
{
	(void)order;
	if (!page)
		return;
	if (--page->refcount.counter > 0)
		return;
	page_unlink(page);
	kfree(page->virtual);
	kfree(page);
}

void *page_address(const struct page *page)
{
	return page->virtual;
}

void get_page(struct page *page)
{
	page->refcount.counter++;
}

void put_page(struct page *page)
{
	__free_pages(page, 0);
}

int page_count(struct page *page)
{
	return page->refcount.counter;
}

int get_order(unsigned long size)
{
	int order = 0;

	while ((PAGE_SIZE << order) < size)
		order++;
	return order;
}
