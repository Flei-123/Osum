/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_OF_H
#define LKPI_LINUX_OF_H
#include <linux/types.h>
#include <linux/err.h>
#include <linux/property.h>
/* x86 has no device tree: Linux's CONFIG_OF=n stubs. */
struct device_node { const char *name; const char *full_name; struct fwnode_handle fwnode; struct device_node *parent; };
struct of_device_id { char compatible[128]; const void *data; };
#define of_match_ptr(x) NULL
/* Bit numbers of device_node.flags in Linux; no node exists here, the constants only let DT-aware helpers compile. */
#define OF_DYNAMIC 1
#define OF_DETACHED 2
#define OF_POPULATED 3
#define OF_POPULATED_BUS 4
#define for_each_child_of_node(parent, child) for (child = NULL; child; )
#define for_each_endpoint_of_node(parent, child) for (child = NULL; child; )
#define for_each_available_child_of_node(parent, child) for (child = NULL; child; )
#define of_node_put(n) do { (void)(n); } while (0)
static inline struct device_node *of_node_get(struct device_node *node) { return node; }
static inline bool of_device_is_available(const struct device_node *device) { (void)device; return false; }
static inline struct device_node *of_find_node_by_name(struct device_node *from, const char *name) { (void)from; (void)name; return NULL; }
static inline struct device_node *of_get_child_by_name(const struct device_node *node, const char *name) { (void)node; (void)name; return NULL; }
static inline struct device_node *of_get_parent(const struct device_node *node) { (void)node; return NULL; }
static inline int of_property_read_u32(const struct device_node *np, const char *propname, u32 *out_value) { (void)np; (void)propname; (void)out_value; return -ENOSYS; }
static inline bool of_property_read_bool(const struct device_node *np, const char *propname) { (void)np; (void)propname; return false; }
static inline int of_property_read_string(const struct device_node *np, const char *propname, const char **out_string) { (void)np; (void)propname; (void)out_string; return -ENOSYS; }
static inline int of_property_count_elems_of_size(const struct device_node *np, const char *propname, int elem_size) { (void)np; (void)propname; (void)elem_size; return -ENOSYS; }
static inline int of_device_is_compatible(const struct device_node *device, const char *compat) { (void)device; (void)compat; return 0; }
static inline int of_alias_get_id(struct device_node *np, const char *stem) { (void)np; (void)stem; return -ENODEV; }
#define of_fwnode_handle(node) ((struct fwnode_handle *)NULL)
static inline int of_node_check_flag(const struct device_node *n, unsigned long flag) { (void)n; (void)flag; return 0; }
static inline void of_node_clear_flag(struct device_node *n, unsigned long flag) { (void)n; (void)flag; }
static inline struct device_node *of_parse_phandle(const struct device_node *np, const char *phandle_name, int index) { (void)np; (void)phandle_name; (void)index; return NULL; }
static inline bool of_property_present(const struct device_node *np, const char *propname) { return of_property_read_bool(np, propname); }
static inline int of_node_test_and_set_flag(struct device_node *n, unsigned long flag) { (void)n; (void)flag; return 0; }
static inline struct device_node *of_get_next_available_child(const struct device_node *node, struct device_node *prev) { (void)node; (void)prev; return NULL; }
#endif
