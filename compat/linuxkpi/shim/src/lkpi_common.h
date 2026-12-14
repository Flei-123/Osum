#ifndef LKPI_COMMON_H
#define LKPI_COMMON_H

/* Shared base runtime (IRQ slots, DMA/pages, PCI function access, heap) used by both the Wi-Fi module set and the DRM
 * modules. Only shim headers here: the DRM ladders compile these units without the mac80211 or DRM headers. */
#include <linux/kernel.h>

struct device;
struct page;

void lkpi_mmio_note_mapping(u64 virt);
void *lkpi_alloc_aligned(size_t size, size_t align);
struct page *lkpi_virt_to_page(const void *addr);
size_t lkpi_heap_used(void);
void *lkpi_devres_alloc(struct device *dev, size_t size, void (*release)(void *payload));
void lkpi_irq_poll(void);
bool lkpi_irq_poll_active(void);

/* Polled-IRQ counters (irq.c); the Wi-Fi diag line prints them. */
struct lkpi_irq_stats {
	u32 polls;
	u32 handler;
	u32 thread;
};

extern struct lkpi_irq_stats lkpi_irq_stats;

#endif
