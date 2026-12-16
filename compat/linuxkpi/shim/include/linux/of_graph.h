/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_OF_GRAPH_H
#define LKPI_LINUX_OF_GRAPH_H
#include <linux/of.h>
struct of_endpoint { unsigned int port; unsigned int id; const struct device_node *local_node; };
static inline struct device_node *of_graph_get_remote_node(const struct device_node *node, u32 port, u32 endpoint) { (void)node; (void)port; (void)endpoint; return NULL; }
static inline struct device_node *of_graph_get_remote_port_parent(const struct device_node *node) { (void)node; return NULL; }
static inline struct device_node *of_graph_get_next_endpoint(const struct device_node *parent, struct device_node *prev) { (void)parent; (void)prev; return NULL; }
static inline int of_graph_parse_endpoint(const struct device_node *node, struct of_endpoint *endpoint) { (void)node; (void)endpoint; return -ENOSYS; }
#endif
