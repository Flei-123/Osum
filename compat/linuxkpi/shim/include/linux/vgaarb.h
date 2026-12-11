/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_VGAARB_H
#define LKPI_LINUX_VGAARB_H
#include <linux/pci.h>
/* One display adapter decodes legacy VGA at a time; the shim never contends for it. */
static inline int vga_get_uninterruptible(struct pci_dev *pdev, unsigned int rsrc) { (void)pdev; (void)rsrc; return 0; }
static inline void vga_put(struct pci_dev *pdev, unsigned int rsrc) { (void)pdev; (void)rsrc; }
static inline int vga_remove_vgacon(struct pci_dev *pdev) { (void)pdev; return 0; }
#ifndef VGA_RSRC_NONE
#define VGA_RSRC_NONE 0x00
#endif
#ifndef VGA_RSRC_LEGACY_IO
#define VGA_RSRC_LEGACY_IO 0x01
#endif
#ifndef VGA_RSRC_LEGACY_MEM
#define VGA_RSRC_LEGACY_MEM 0x02
#endif
#ifndef VGA_RSRC_NORMAL_IO
#define VGA_RSRC_NORMAL_IO 0x04
#endif
#ifndef VGA_RSRC_NORMAL_MEM
#define VGA_RSRC_NORMAL_MEM 0x08
#endif
#endif
