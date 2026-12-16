/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SHRINKER_H
#define LKPI_LINUX_SHRINKER_H
#include <linux/types.h>
#include <linux/gfp.h>
struct mem_cgroup;
struct shrink_control {
	gfp_t gfp_mask;
	int nid;
	unsigned long nr_to_scan;
	unsigned long nr_scanned;
	struct mem_cgroup *memcg;
};
/* Values of the Linux ABI: the scan callback returns SHRINK_STOP to abort, the count callback SHRINK_EMPTY for "none". */
#define SHRINK_STOP (~0UL)
#define SHRINK_EMPTY (~0UL - 1)
#define DEFAULT_SEEKS 2
struct shrinker {
	unsigned long (*count_objects)(struct shrinker *shrink, struct shrink_control *sc);
	unsigned long (*scan_objects)(struct shrinker *shrink, struct shrink_control *sc);
	long batch;
	int seeks;
	unsigned int flags;
	void *private_data;
};
struct shrinker *shrinker_alloc(unsigned int flags, const char *fmt, ...) __printf(2, 3);
void shrinker_register(struct shrinker *shrinker);
void shrinker_free(struct shrinker *shrinker);
#endif
