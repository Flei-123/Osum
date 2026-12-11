/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_APERTURE_H
#define LKPI_LINUX_APERTURE_H
#include <linux/types.h>
struct pci_dev;
struct platform_device;
/* Boot framebuffer hand-over: the DRM driver takes the aperture from whoever scans out the firmware framebuffer. */
int aperture_remove_conflicting_devices(resource_size_t base, resource_size_t size, const char *name);
int aperture_remove_conflicting_pci_devices(struct pci_dev *pdev, const char *name);
#endif
