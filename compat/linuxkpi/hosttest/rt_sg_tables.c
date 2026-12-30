// SPDX-License-Identifier: GPL-2.0-only
// Scatterlist tables of several arrays: freeing one gives every array back, whatever the driver did to its entries.
#include <linux/kernel.h>
#include <linux/scatterlist.h>
#include "rt_check.h"

/* Entries around the edges of an array (its last entry is the link to the next one). */
static const unsigned int table_entries[] = { 1, SG_MAX_SINGLE_ALLOC, SG_MAX_SINGLE_ALLOC + 1, 2 * SG_MAX_SINGLE_ALLOC, 5000 };

/* i915 sizes a table by pages, merges neighbours into one entry and ends the table at the last entry it used. */
static bool freed_completely(unsigned int entries, unsigned int used_entries)
{
	size_t before = lkpi_heap_used();
	struct scatterlist *sg;
	struct sg_table table;
	unsigned int i;

	if (sg_alloc_table(&table, entries, GFP_KERNEL) || sg_nents(table.sgl) != (int)entries)
		return false;
	for (i = 1, sg = table.sgl; i < used_entries; i++)
		sg = sg_next(sg);
	sg_mark_end(sg);
	sg_free_table(&table);
	return lkpi_heap_used() == before && !table.sgl && !table.orig_nents;
}

void sg_table_paths(void)
{
	bool whole = true, shortened = true;
	unsigned int i;

	for (i = 0; i < ARRAY_SIZE(table_entries); i++) {
		whole = whole && freed_completely(table_entries[i], table_entries[i]);
		shortened = shortened && freed_completely(table_entries[i], 1);
	}
	check(whole, "a table of any size is freed completely");
	check(shortened, "a table that ends early is freed completely, too");
}
