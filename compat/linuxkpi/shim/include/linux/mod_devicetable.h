/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_MOD_DEVICETABLE_H
#define LKPI_LINUX_MOD_DEVICETABLE_H
#include <linux/types.h>
#include <linux/uuid.h>
#define PCI_ANY_ID (~0U)
typedef unsigned long kernel_ulong_t;
#define PCI_DEVICE(vend, dev) \
	.vendor = (vend), .device = (dev), .subvendor = PCI_ANY_ID, .subdevice = PCI_ANY_ID
struct pci_device_id {
	u32 vendor;
	u32 device;
	u32 subvendor;
	u32 subdevice;
	u32 class;
	u32 class_mask;
	unsigned long driver_data;
};
#define AUXILIARY_NAME_SIZE 40
struct auxiliary_device_id {
	char name[AUXILIARY_NAME_SIZE];
	kernel_ulong_t driver_data;
};
#endif
