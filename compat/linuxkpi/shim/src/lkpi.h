#ifndef LKPI_INTERNAL_H
#define LKPI_INTERNAL_H

#include <linux/kernel.h>
#include <linux/pci.h>
#include <drm/drm_core.h>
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
int lkpi_pci_probe_status(void);

void *lkpi_vram_map(void);
int lkpi_vram_create_object(struct drm_device *dev, size_t size,
			    struct drm_gem_vram_object **out, u32 *handle);
void lkpi_vram_destroy_object(struct drm_gem_vram_object *gbo);
void lkpi_vram_release(struct drm_device *dev);
void lkpi_kms_release(struct drm_device *dev);
void lkpi_fbdev_release(struct drm_device *dev);
bool lkpi_fbdev_target(u8 **base, u32 *width, u32 *height, u32 *pitch);
void lkpi_backend_register(struct drm_device *dev);
void lkpi_backend_unregister(struct drm_device *dev);

#endif
