/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_CACHE_H
#define LKPI_LINUX_CACHE_H
#define L1_CACHE_SHIFT 6
#define L1_CACHE_BYTES (1 << L1_CACHE_SHIFT)
#define SMP_CACHE_BYTES L1_CACHE_BYTES
#define ____cacheline_aligned __attribute__((aligned(L1_CACHE_BYTES)))
#define __cacheline_aligned __attribute__((aligned(L1_CACHE_BYTES)))
#define cache_line_size() L1_CACHE_BYTES
#endif
