/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_MMZONE_H
#define LKPI_LINUX_MMZONE_H
#include <linux/types.h>
#define MAX_PAGE_ORDER 10
#define NR_PAGE_ORDERS (MAX_PAGE_ORDER + 1)
typedef struct pglist_data {
	int node_id;
} pg_data_t;
#ifndef MAX_NR_ZONES
#define MAX_NR_ZONES 4
#endif
#endif
