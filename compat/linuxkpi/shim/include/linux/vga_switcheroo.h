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
enum vga_switcheroo_state { VGA_SWITCHEROO_OFF, VGA_SWITCHEROO_ON, VGA_SWITCHEROO_NOT_FOUND };
enum vga_switcheroo_client_id { VGA_SWITCHEROO_UNKNOWN_ID = 0x1000, VGA_SWITCHEROO_IGD = 0, VGA_SWITCHEROO_DIS, VGA_SWITCHEROO_MAX_CLIENTS };
enum vga_switcheroo_handler_flags_t { VGA_SWITCHEROO_CAN_SWITCH_DDC = (1 << 0), VGA_SWITCHEROO_NEEDS_EDP_CONFIG = (1 << 1) };
struct vga_switcheroo_client_ops {
	void (*set_gpu_state)(struct pci_dev *dev, enum vga_switcheroo_state);
	void (*reprobe)(struct pci_dev *dev);
	bool (*can_switch)(struct pci_dev *dev);
	void (*gpu_bound)(struct pci_dev *dev, enum vga_switcheroo_client_id);
};
#endif
