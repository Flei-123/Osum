/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_ACPI_AMD_WBRF_H
#define LKPI_LINUX_ACPI_AMD_WBRF_H
#include <linux/types.h>
static inline bool acpi_amd_wbrf_supported_consumer(struct device *dev) { (void)dev; return false; }
#endif
