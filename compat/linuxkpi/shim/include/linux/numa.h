/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_NUMA_H
#define LKPI_LINUX_NUMA_H
/* One memory node: every allocation hint means "anywhere". */
#define NUMA_NO_NODE (-1)
#define num_possible_nodes() 1
#endif
