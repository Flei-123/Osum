/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_OF_DEVICE_H
#define LKPI_LINUX_OF_DEVICE_H
#include <linux/of.h>
struct device;
static inline const struct of_device_id *of_match_device(const struct of_device_id *matches, const struct device *dev) { (void)matches; (void)dev; return NULL; }
#endif
