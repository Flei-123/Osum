/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_VGA_SWITCHEROO_H
#define LKPI_LINUX_VGA_SWITCHEROO_H
#include <linux/err.h>
struct pci_dev;
struct i2c_adapter;
/* No hybrid-graphics muxes: every call is the "switcheroo not built in" stub of Linux. */
static inline void vga_switcheroo_process_delayed_switch(void) { }
static inline struct i2c_adapter *vga_switcheroo_lock_ddc(struct pci_dev *pdev) { (void)pdev; return ERR_PTR(-ENODEV); }
static inline int vga_switcheroo_unlock_ddc(struct pci_dev *pdev) { (void)pdev; return -ENODEV; }
#endif
