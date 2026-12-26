/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_APERTURE_H
#define LKPI_LINUX_APERTURE_H
#include <linux/types.h>
struct pci_dev;
struct platform_device;
/* CONFIG_APERTURE_HELPERS=n: no Linux framebuffer driver can own the aperture. The kernel's own boot scan-out is taken over
 * later, when the driver's buffer becomes the panel (k_panel_attach). */
static inline int devm_aperture_acquire_for_platform_device(struct platform_device *pdev, resource_size_t base, resource_size_t size) { (void)pdev; (void)base; (void)size; return 0; }
static inline int aperture_remove_conflicting_devices(resource_size_t base, resource_size_t size, const char *name) { (void)base; (void)size; (void)name; return 0; }
static inline int aperture_remove_conflicting_pci_devices(struct pci_dev *pdev, const char *name) { (void)pdev; (void)name; return 0; }
#endif
