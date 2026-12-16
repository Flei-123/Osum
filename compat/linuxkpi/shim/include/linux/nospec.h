/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_NOSPEC_H
#define LKPI_LINUX_NOSPEC_H
#include <linux/types.h>
/* Clamp an index below size without a branch the CPU could mispredict (same mask trick as Linux's generic version). */
static inline unsigned long array_index_mask_nospec(unsigned long index, unsigned long size) { return ~(long)(index | (size - 1UL - index)) >> (sizeof(long) * 8 - 1); }
#define array_index_nospec(index, size) ((__typeof__(index))((index) & array_index_mask_nospec((index), (size))))
#endif
