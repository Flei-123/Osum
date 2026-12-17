/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_GFP_H
#define LKPI_LINUX_GFP_H
#include <linux/kernel.h>
#define __GFP_NOWARN 0U
#define __GFP_COMP 0U
#define __GFP_NORETRY 0U
#define __GFP_NOMEMALLOC 0U
#define __GFP_RETRY_MAYFAIL 0U
#define __GFP_NOFAIL 0U
#define __GFP_THISNODE 0U
#define __GFP_HIGHMEM 0U
#define __GFP_RECLAIM 0U
#define __GFP_KSWAPD_RECLAIM 0U
#define GFP_USER 0U
#define GFP_KERNEL_ACCOUNT 0U
#define GFP_HIGHUSER 0U
#define GFP_HIGHUSER_MOVABLE 0U
#define GFP_DMA32 0U
#define GFP_NOIO 0U
#define GFP_NOFS 0U
#define __GFP_ACCOUNT 0U
/* xarray keeps its marks above the GFP bits of a gfp_t; the shim flags are all zero, so the first free bit is a constant. */
#define __GFP_BITS_SHIFT 27
#define __GFP_BITS_MASK ((1U << __GFP_BITS_SHIFT) - 1)
/* Linux zone bits: radix-tree.c stores its root flags in them (BUILD_BUG_ON(ROOT_IS_IDR & ~GFP_ZONEMASK)); the shim never sets them. */
#define GFP_ZONEMASK 0x0fU
#define GFP_DMA 0U
#define GFP_NOWAIT 0U
#ifndef __GFP_RECLAIMABLE
#define __GFP_RECLAIMABLE 0U
#endif
#ifndef __GFP_MOVABLE
#define __GFP_MOVABLE 0U
#endif
#ifndef __GFP_DMA32
#define __GFP_DMA32 0U
#endif
#ifndef __GFP_DIRECT_RECLAIM
#define __GFP_DIRECT_RECLAIM 0U
#endif
static inline bool gfpflags_allow_blocking(const gfp_t gfp_flags)
{
	return !!(gfp_flags & __GFP_DIRECT_RECLAIM);
}
#endif
