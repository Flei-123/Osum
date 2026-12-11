/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_HWMON_H
#define LKPI_LINUX_HWMON_H
#include <linux/device.h>
/* Sensor registration: a hwmon device is a name plus an ops table the runtime may expose to userland later. */
struct hwmon_chip_info;
struct device *hwmon_device_register_with_info(struct device *dev, const char *name, void *drvdata, const struct hwmon_chip_info *info, const struct attribute_group **extra_groups);
void hwmon_device_unregister(struct device *dev);
#endif
