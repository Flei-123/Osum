/* SPDX-License-Identifier: GPL-2.0-only */
/* Forwarder: ilog2() and the power-of-two helpers are in kernel.h. */
#include <linux/kernel.h>
static inline int __ilog2_u32(u32 n) { return 31 - __builtin_clz(n); }
