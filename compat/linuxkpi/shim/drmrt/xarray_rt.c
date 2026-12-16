// SPDX-License-Identifier: GPL-2.0-only
// XArray/IDR node slab cache and RCU release needed by unmodified lib/xarray.c and lib/idr.c without lib/radix-tree.c.
#include <linux/idr.h>
#include <linux/slab.h>
#include <linux/string.h>
#include <linux/xarray.h>
#include <osum/drmrt.h>

struct kmem_cache *radix_tree_node_cachep;

int lkpi_xarray_init(void)
{
	if (radix_tree_node_cachep)
		return 0;
	radix_tree_node_cachep = kmem_cache_create("radix_tree_node", sizeof(struct xa_node), 0, 0, NULL);
	return radix_tree_node_cachep ? 0 : -ENOMEM;
}

void radix_tree_node_rcu_free(struct rcu_head *head)
{
	struct xa_node *node = container_of(head, struct xa_node, rcu_head);

	/* xarray.c expects slab-reused nodes to arrive with zeroed slots/marks and an initialized list head. */
	memset(node->slots, 0, sizeof(node->slots));
	memset(node->marks, 0, sizeof(node->marks));
	INIT_LIST_HEAD(&node->private_list);
	kmem_cache_free(radix_tree_node_cachep, node);
}

void idr_destroy(struct idr *idr)
{
	xa_destroy(&idr->idr_rt);
}
