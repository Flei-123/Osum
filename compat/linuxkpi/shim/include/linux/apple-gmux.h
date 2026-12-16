/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_APPLE_GMUX_H
#define LKPI_LINUX_APPLE_GMUX_H
#include <linux/types.h>
static inline bool apple_gmux_present(void) { return false; }
struct pnp_dev;
static inline bool apple_gmux_detect(struct pnp_dev *pnp_dev, bool *indexed_ret) { (void)pnp_dev; (void)indexed_ret; return false; }
#endif
