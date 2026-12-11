/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_WRITEBACK_H
#define LKPI_LINUX_WRITEBACK_H
#include <linux/types.h>
/* The slice of the page-writeback interface shmem users fill in; there is no writeback machinery behind it. */
enum writeback_sync_modes { WB_SYNC_NONE, WB_SYNC_ALL };
struct writeback_control {
	long nr_to_write;
	long pages_skipped;
	loff_t range_start;
	loff_t range_end;
	enum writeback_sync_modes sync_mode;
	unsigned for_kupdate:1;
	unsigned for_background:1;
	unsigned tagged_writepages:1;
	unsigned for_reclaim:1;
	unsigned range_cyclic:1;
	unsigned for_sync:1;
};
#ifndef SWAP_CLUSTER_MAX
#define SWAP_CLUSTER_MAX 32UL
#endif
#endif
