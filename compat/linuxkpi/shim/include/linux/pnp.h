/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PNP_H
#define LKPI_LINUX_PNP_H
#include <linux/device.h>
/* CONFIG_PNP=n */
static inline int pnp_range_reserved(resource_size_t start, resource_size_t end) { (void)start; (void)end; return 0; }
#endif
