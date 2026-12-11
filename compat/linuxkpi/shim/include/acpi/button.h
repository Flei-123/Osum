/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ACPI_BUTTON_H
#define LKPI_ACPI_BUTTON_H
#include <linux/notifier.h>
#define ACPI_BUTTON_NOTIFY_STATUS 0x80
static inline int acpi_lid_open(void) { return 1; }
#endif
