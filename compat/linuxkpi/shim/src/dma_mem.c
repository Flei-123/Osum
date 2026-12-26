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

struct page *virt_to_page(const void *addr)
{
	return pfn_to_page((unsigned long)addr >> PAGE_SHIFT);
}

phys_addr_t page_to_phys(const struct page *page)
{
	return page ? (phys_addr_t)(unsigned long)page->virtual : 0;
}

unsigned long page_to_pfn(const struct page *page)
{
	return (unsigned long)(page_to_phys(page) >> PAGE_SHIFT);
}

struct page *nth_page(struct page *page, int n)
{
	return page ? pfn_to_page(page_to_pfn(page) + n) : NULL;
}

/* A block lies at a multiple of its size, as in Linux: drivers count on it, and it never leaves its section of the page map
 * (page_map.c), so `page + n` is the n-th page of the block. */
struct page *alloc_pages(gfp_t gfp, unsigned int order)
{
	void *block = lkpi_alloc_aligned(PAGE_SIZE << order, PAGE_SIZE << order);
	struct page *head;

	(void)gfp;
	if (!block)
		return NULL;
	head = lkpi_pages_claim(block, order);
	if (!head)
		kfree(block);
	return head;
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
	lkpi_pages_forget(head);
	kfree(head->virtual);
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
