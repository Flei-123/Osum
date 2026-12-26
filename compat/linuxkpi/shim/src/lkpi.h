#ifndef LKPI_INTERNAL_H
#define LKPI_INTERNAL_H

#include <linux/kernel.h>
#include <linux/pci.h>
#include <osum/osum_if.h>

void lkpi_heap_release(void);
void *lkpi_alloc_aligned(size_t size, size_t align);
void *lkpi_pages_alloc(size_t size);
bool lkpi_pages_free(const void *ptr);
size_t lkpi_pages_used(void);
void lkpi_pages_release(void);

#define LKPI_PAGES_RUN_MAX 1024ULL
size_t lkpi_heap_used(void);

int lkpi_pci_attach(u64 state);
u64 lkpi_kernel_state(void);
void lkpi_mmio_note_mapping(u64 virt);
int lkpi_probe_or_teardown(void (*teardown)(u64 state), u64 state);
/* Hooks of the DRM entry: asked around the probe of a display-class function (claim returns 0 or -errno). */
struct lkpi_display_hooks {
	int (*claim)(const char *driver);
	void (*release)(void);
};
void lkpi_pci_display_hooks(const struct lkpi_display_hooks *hooks);
/* True while the bound driver holds the boot display. */
bool lkpi_pci_display_claimed(void);
/* Test packages: the attached function shows the driver this id. */
void lkpi_pci_test_id(u16 vendor, u16 id, u32 class_code);

/* Start and end of a base module: ABI check, release of the heap. */
int lkpi_shim_start(u64 state);
void lkpi_shim_stop(u64 state);

#endif
