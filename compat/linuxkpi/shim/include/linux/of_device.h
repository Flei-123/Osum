/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_OF_DEVICE_H
#define LKPI_LINUX_OF_DEVICE_H
#include <linux/of.h>
struct device;
static inline const struct of_device_id *of_match_device(const struct of_device_id *matches, const struct device *dev) { (void)matches; (void)dev; return NULL; }
struct device_driver;
struct kobj_uevent_env;
static inline int of_driver_match_device(struct device *dev, const struct device_driver *drv) { (void)dev; (void)drv; return 0; }
static inline int of_device_uevent_modalias(const struct device *dev, struct kobj_uevent_env *env) { (void)dev; (void)env; return -ENODEV; }
static inline ssize_t of_device_modalias(struct device *dev, char *str, ssize_t len) { (void)dev; (void)str; (void)len; return -ENODEV; }
#endif
