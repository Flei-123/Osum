/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_VGAARB_H
#define LKPI_LINUX_VGAARB_H
#include <linux/pci.h>
/* One display adapter decodes legacy VGA at a time; the shim never contends for it. */
static inline int vga_get_uninterruptible(struct pci_dev *pdev, unsigned int rsrc) { (void)pdev; (void)rsrc; return 0; }
static inline void vga_put(struct pci_dev *pdev, unsigned int rsrc) { (void)pdev; (void)rsrc; }
static inline int vga_remove_vgacon(struct pci_dev *pdev) { (void)pdev; return 0; }
#endif
