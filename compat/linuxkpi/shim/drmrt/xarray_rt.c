// SPDX-License-Identifier: GPL-2.0-only
// Start-up of the unmodified lib/radix-tree.c (node cache, per-CPU preload), which the shim links as a tree unit
// (LKPI_DRM_RT_TREE_UNITS in flags.sh) because lib/idr.c stands on its internals.
#include <linux/idr.h>
#include <osum/drmrt.h>

/* Neither is declared by a header the DRM code includes: the kernel calls radix_tree_init() from start_kernel(). */
extern struct kmem_cache *radix_tree_node_cachep;
void radix_tree_init(void);

int lkpi_xarray_init(void)
{
	if (radix_tree_node_cachep)
		return 0;
	radix_tree_init();
	return radix_tree_node_cachep ? 0 : -ENOMEM;
}
