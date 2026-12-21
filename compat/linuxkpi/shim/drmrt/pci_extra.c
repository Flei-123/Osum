// SPDX-License-Identifier: GPL-2.0-only
// PCI bus resource allocation / Resizable BAR queries and pre-Gen6 GMCH AGP bridge fallback (no AGP host bridge driver).
#include <drm/intel/intel-gtt.h>
#include <linux/errno.h>
#include <linux/pci.h>
#include <linux/scatterlist.h>

struct resource *pci_bus_resource_n(const struct pci_bus *bus, int n)
{
	(void)bus;
	(void)n;
	return NULL;
}

u32 pci_rebar_get_possible_sizes(struct pci_dev *pdev, int bar)
{
	(void)pdev;
	(void)bar;
	return 0;
}

int pci_resize_resource(struct pci_dev *dev, int resno, int size, int exclude_bars)
{
	(void)dev;
	(void)resno;
	(void)size;
	(void)exclude_bars;
	return -EOPNOTSUPP;
}

void pci_release_resource(struct pci_dev *dev, int resno)
{
	(void)dev;
	(void)resno;
}

int pci_bus_alloc_resource(struct pci_bus *bus, struct resource *res, resource_size_t size, resource_size_t align,
			   resource_size_t min, unsigned long type_mask,
			   resource_size_t (*alignf)(void *, const struct resource *, resource_size_t, resource_size_t),
			   void *alignf_data)
{
	(void)bus; (void)res; (void)size; (void)align; (void)min; (void)type_mask; (void)alignf; (void)alignf_data;
	return -ENOMEM;
}

void pci_assign_unassigned_bus_resources(struct pci_bus *bus)
{
	(void)bus;
}

resource_size_t pcibios_align_resource(void *data, const struct resource *res, resource_size_t size, resource_size_t align)
{
	(void)data;
	(void)size;
	(void)align;
	return res->start;
}

/* Gen2-5 GMCH AGP bridge (drivers/char/agp/intel-gtt.c): not built in Osum (target hardware is Gen6+ integrated/discrete).
 * Returning 0 from intel_gmch_probe() makes intel_ggtt_gmch_probe() fail cleanly with -EIO on legacy GMA parts. */
int intel_gmch_probe(struct pci_dev *bridge_pdev, struct pci_dev *gpu_pdev, struct agp_bridge_data *bridge)
{
	(void)bridge_pdev;
	(void)gpu_pdev;
	(void)bridge;
	return 0;
}

void intel_gmch_remove(void)
{
}

bool intel_gmch_enable_gtt(void)
{
	return false;
}

void intel_gmch_gtt_get(u64 *gtt_total, phys_addr_t *mappable_base, resource_size_t *mappable_end)
{
	if (gtt_total)
		*gtt_total = 0;
	if (mappable_base)
		*mappable_base = 0;
	if (mappable_end)
		*mappable_end = 0;
}

void intel_gmch_gtt_flush(void)
{
}

void intel_gmch_gtt_insert_page(dma_addr_t addr, unsigned int pg, unsigned int flags)
{
	(void)addr; (void)pg; (void)flags;
}

void intel_gmch_gtt_insert_sg_entries(struct sg_table *st, unsigned int pg_start, unsigned int flags)
{
	(void)st; (void)pg_start; (void)flags;
}

void intel_gmch_gtt_clear_range(unsigned int first_entry, unsigned int num_entries)
{
	(void)first_entry; (void)num_entries;
}
