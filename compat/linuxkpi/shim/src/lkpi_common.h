#ifndef LKPI_COMMON_H
#define LKPI_COMMON_H

/* Shared base runtime (IRQ slots, DMA/pages, PCI function access, heap) used by both the Wi-Fi module set and the DRM
 * modules. Only shim headers here: the DRM ladders compile these units without the mac80211 or DRM headers. */
#include <linux/kernel.h>
#include <linux/list.h>

struct device;
struct page;
struct pci_dev;

/* pci_platform.c: the bound function and the read-only chipset functions that pci_get_* can find. */
typedef unsigned long long (*lkpi_chipset_read_t)(unsigned long long devfn, unsigned long long offset);
void lkpi_pci_platform_attach(struct pci_dev *bound);
void lkpi_pci_chipset_window(lkpi_chipset_read_t read);
typedef unsigned long long (*lkpi_table_copy_fn)(unsigned long long phys, unsigned long long size, void *dst);
/* Same reason as the chipset window: only the DRM entry names k_gpu_opregion. */
void lkpi_table_copy_window(lkpi_table_copy_fn copy);
bool lkpi_pci_is_platform(const struct pci_dev *dev);
u32 lkpi_pci_platform_dword(unsigned int devfn, unsigned int offset);

void lkpi_mmio_note_mapping(u64 virt);
void *lkpi_alloc_aligned(size_t size, size_t align);
/* page_map.c: a fresh block becomes pages, and stops being pages before it is freed. */
struct page *lkpi_pages_claim(void *block, unsigned int order);
void lkpi_pages_forget(struct page *head);
size_t lkpi_heap_used(void);
void *lkpi_devres_alloc(struct device *dev, size_t size, void (*release)(void *payload));
/* What the driver core does after remove() and after a failed probe(): runs the devm_* releases of <dev>, newest first. */
void lkpi_devres_release(struct device *dev);
void lkpi_irq_poll(void);
/* Set by wake_up_state() for the running task, read by schedule_timeout(). */
extern bool lkpi_task_woken;
void lkpi_call_begin(void);
bool lkpi_call_end(void);
bool lkpi_call_signal(void);
bool lkpi_irq_poll_active(void);

/* Polled-IRQ counters (irq.c); the Wi-Fi diag line prints them. */
struct lkpi_irq_stats {
	u32 polls;
	u32 handler;
	u32 thread;
};

extern struct lkpi_irq_stats lkpi_irq_stats;

/* Entry on a list that is NULL or self-linked when off it (timers, work items). */
static inline bool lkpi_linked(const struct list_head *entry)
{
	return entry->next && entry->next != entry;
}

static inline void lkpi_unlink(struct list_head *entry)
{
	if (lkpi_linked(entry))
		list_del_init(entry);
}

/* Jiffies clock, timers and work items (time.c, sched.c, workqueue.c). Work items only start from the module's own flow,
 * never inside a driver op (lkpi_work_hold) or inside another flow. */
#define LKPI_NS_PER_JIFFY (NSEC_PER_SEC / HZ)
void lkpi_timers_run(unsigned long now);
void lkpi_work_run(void);
void lkpi_work_hold(void);
void lkpi_work_release(void);
void lkpi_time_advance_ns(u64 ns);
void lkpi_time_resched(void);
void lkpi_time_sleep_ns(u64 ns);
void lkpi_time_tick(void);
u64 lkpi_time_ns(void);
/* Kernel clock reads that were 0 or went backwards and were replaced by the last valid one (time.c). */
extern unsigned int lkpi_clock_invalid;
void lkpi_softirq_set(void (*run)(void));
void lkpi_softirq_run(void);

#endif
