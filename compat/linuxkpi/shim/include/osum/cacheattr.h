/* SPDX-License-Identifier: GPL-2.0-only */
/* The kernel's cache attribute (OSUM_IOREMAP_*) for a Linux page protection (drmrt/vmap.c). */
#ifndef OSUM_CACHEATTR_H
#define OSUM_CACHEATTR_H

#include <linux/pgtable.h>
#include <linux/types.h>

u64 lkpi_cache_attr(pgprot_t prot);

#endif
