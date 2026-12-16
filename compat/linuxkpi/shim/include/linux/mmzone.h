/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_MMZONE_H
#define LKPI_LINUX_MMZONE_H
#include <linux/types.h>
#define MAX_PAGE_ORDER 10
#define NR_PAGE_ORDERS (MAX_PAGE_ORDER + 1)
#ifndef MAX_NR_ZONES
#define MAX_NR_ZONES 4
#endif
struct zone {
	unsigned long managed_pages;
};
typedef struct pglist_data {
	int node_id;
	struct zone node_zones[MAX_NR_ZONES];
} pg_data_t;
static inline unsigned long zone_managed_pages(struct zone *zone) { return zone->managed_pages; }
extern struct pglist_data *node_data[];
#define NODE_DATA(nid) (node_data[nid])
#define for_each_online_node(nid) for ((nid) = 0; (nid) < 1; (nid)++)
#endif
