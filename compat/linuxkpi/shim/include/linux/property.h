/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PROPERTY_H
#define LKPI_LINUX_PROPERTY_H
#include <linux/types.h>
#include <linux/err.h>
struct device;
/* Firmware node properties: no ACPI/DT node backs a shim device, so lookups find nothing. */
struct fwnode_handle { struct fwnode_handle *secondary; };
static inline bool device_property_present(const struct device *dev, const char *propname) { (void)dev; (void)propname; return false; }
static inline int device_property_read_u32(const struct device *dev, const char *propname, u32 *val) { (void)dev; (void)propname; (void)val; return -EINVAL; }
static inline int device_property_read_string(const struct device *dev, const char *propname, const char **val) { (void)dev; (void)propname; (void)val; return -EINVAL; }
static inline struct fwnode_handle *dev_fwnode(const struct device *dev) { (void)dev; return NULL; }
static inline struct fwnode_handle *fwnode_handle_get(struct fwnode_handle *fwnode) { return fwnode; }
static inline void fwnode_handle_put(struct fwnode_handle *fwnode) { (void)fwnode; }
static inline struct fwnode_handle *device_get_next_child_node(const struct device *dev, struct fwnode_handle *child) { (void)dev; (void)child; return NULL; }
static inline bool fwnode_property_present(const struct fwnode_handle *fwnode, const char *propname) { (void)fwnode; (void)propname; return false; }
#endif
