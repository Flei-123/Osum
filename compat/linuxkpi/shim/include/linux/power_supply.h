/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_POWER_SUPPLY_H
#define LKPI_LINUX_POWER_SUPPLY_H
#include <linux/device.h>
static inline int power_supply_is_system_supplied(void) { return 1; }
#endif
