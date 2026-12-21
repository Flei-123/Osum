/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_COMPONENT_H
#define LKPI_LINUX_COMPONENT_H
#include <linux/device.h>
struct component_ops { int (*bind)(struct device *comp, struct device *master, void *master_data); void (*unbind)(struct device *comp, struct device *master, void *master_data); };
struct component_master_ops { int (*bind)(struct device *master); void (*unbind)(struct device *master); };
struct component_match;
int component_add(struct device *dev, const struct component_ops *ops);
int component_add_typed(struct device *dev, const struct component_ops *ops, int subcomponent);
void component_del(struct device *dev, const struct component_ops *ops);
int component_bind_all(struct device *master, void *master_data);
void component_unbind_all(struct device *master, void *master_data);
int component_release_of(struct device *dev, void *data);
int component_compare_of(struct device *dev, void *data);
#endif
