/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_MEMREMAP_H
#define LKPI_LINUX_MEMREMAP_H
/* Device-private memory (ZONE_DEVICE) does not exist in the shim; memremap() itself is in io.h. */
#include <linux/io.h>
#endif
