/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_MFD_CORE_H
#define LKPI_LINUX_MFD_CORE_H
#include <linux/platform_device.h>
struct platform_device;
struct software_node;
struct mfd_cell_acpi_match;
struct mfd_cell {
	const char *name;
	int id;
	int level;
	int (*enable)(struct platform_device *dev);
	int (*disable)(struct platform_device *dev);
	int (*suspend)(struct platform_device *dev);
	int (*resume)(struct platform_device *dev);
	void *platform_data;
	size_t pdata_size;
	const struct software_node *swnode;
	const char *of_compatible;
	const u64 of_reg;
	bool use_of_reg;
	const struct mfd_cell_acpi_match *acpi_match;
	int num_resources;
	const struct resource *resources;
	bool ignore_resource_conflicts;
	bool pm_runtime_no_callbacks;
	const char * const *parent_supplies;
	int num_parent_supplies;
};
#endif
