#include "lkpi.h"

#define CLAIM_MAX 16
#define MAPPING_MAX 8

struct claim {
	struct resource res;
	struct resource *parent;
	bool used;
};

struct mapping {
	resource_size_t phys;
	unsigned long size;
	u64 attr;
	u64 virt;
};

struct resource ioport_resource = { .start = 0, .end = 0xffff, .name = "PCI IO", .flags = IORESOURCE_IO };
struct resource iomem_resource = { .start = 0, .end = ~0ULL, .name = "PCI mem", .flags = IORESOURCE_MEM };

static struct claim claims[CLAIM_MAX];
static struct mapping mappings[MAPPING_MAX];
static unsigned int mapping_count;

struct resource *__request_region(struct resource *parent, resource_size_t start,
				  resource_size_t count, const char *name, int flags)
{
	resource_size_t end = start + count - 1;
	unsigned int i;
	struct claim *free_slot = NULL;

	(void)flags;
	if (count == 0)
		return NULL;
	for (i = 0; i < CLAIM_MAX; i++) {
		struct claim *c = &claims[i];

		if (!c->used) {
			if (!free_slot)
				free_slot = c;
			continue;
		}
		if (c->parent == parent && start <= c->res.end && end >= c->res.start)
			return NULL;
	}
	if (!free_slot)
		return NULL;
	free_slot->used = true;
	free_slot->parent = parent;
	free_slot->res.start = start;
	free_slot->res.end = end;
	free_slot->res.name = name;
	free_slot->res.flags = parent->flags;
	return &free_slot->res;
}

void __release_region(struct resource *parent, resource_size_t start, resource_size_t count)
{
	resource_size_t end = start + count - 1;
	unsigned int i;

	for (i = 0; i < CLAIM_MAX; i++) {
		struct claim *c = &claims[i];

		if (c->used && c->parent == parent && c->res.start == start && c->res.end == end) {
			c->used = false;
			return;
		}
	}
}

/* The kernel keeps one cache type per 2 MiB window, so a cached mapping is only reused for the same attribute. */
static void __iomem *ioremap_attr(resource_size_t phys, unsigned long size, u64 attr)
{
	u64 virt;
	unsigned int i;

	for (i = 0; i < mapping_count; i++) {
		const struct mapping *m = &mappings[i];

		if (m->attr == attr && phys >= m->phys && phys + size <= m->phys + m->size)
			return (void __iomem *)(m->virt + (phys - m->phys));
	}
	virt = k_ioremap_attr(phys, size, attr);
	if (!virt)
		return NULL;
	lkpi_mmio_note_mapping(virt);
	if (mapping_count < MAPPING_MAX) {
		mappings[mapping_count].phys = phys;
		mappings[mapping_count].size = size;
		mappings[mapping_count].attr = attr;
		mappings[mapping_count].virt = virt;
		mapping_count++;
	}
	return (void __iomem *)virt;
}

void __iomem *ioremap(resource_size_t phys, unsigned long size)
{
	return ioremap_attr(phys, size, OSUM_IOREMAP_UC);
}

void __iomem *ioremap_wc(resource_size_t phys, unsigned long size)
{
	return ioremap_attr(phys, size, OSUM_IOREMAP_WC);
}

void __iomem *ioremap_cache(resource_size_t phys, unsigned long size)
{
	return ioremap_attr(phys, size, OSUM_IOREMAP_WB);
}

/* iounmap is a no-op (kernel windows live until the module unloads), so the managed variant needs no devres entry. */
void __iomem *devm_ioremap_wc(struct device *dev, resource_size_t offset, resource_size_t size)
{
	(void)dev;
	return ioremap_wc(offset, size);
}

void iounmap(volatile void __iomem *addr)
{
	(void)addr;
}

int release_resource(struct resource *old)
{
	unsigned int i;

	if (!old)
		return 0;
	for (i = 0; i < CLAIM_MAX; i++) {
		if (claims[i].used && &claims[i].res == old) {
			claims[i].used = false;
			return 0;
		}
	}
	return 0;
}

struct resource *devm_request_mem_region(struct device *dev, resource_size_t start, resource_size_t n, const char *name)
{
	(void)dev;
	return __request_region(&iomem_resource, start, n, name, 0);
}

void *memremap(resource_size_t offset, size_t size, unsigned long flags)
{
	if (flags & MEMREMAP_WC)
		return (void *)ioremap_wc(offset, size);
	if (flags & MEMREMAP_WB)
		return (void *)ioremap_cache(offset, size);
	return (void *)ioremap(offset, size);
}

void memunmap(void *addr)
{
	iounmap((volatile void __iomem *)addr);
}
