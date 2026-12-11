/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SYSFS_H
#define LKPI_LINUX_SYSFS_H
#include <linux/kobject.h>
/* No sysfs tree: attribute registration is accepted and discarded by the runtime. */
struct attribute { const char *name; unsigned short mode; };
struct attribute_group { const char *name; struct attribute **attrs; };
int sysfs_create_group(struct kobject *kobj, const struct attribute_group *grp);
void sysfs_remove_group(struct kobject *kobj, const struct attribute_group *grp);
int sysfs_emit(char *buf, const char *fmt, ...) __printf(2, 3);
#endif
