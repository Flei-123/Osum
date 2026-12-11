/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_MMU_NOTIFIER_H
#define LKPI_LINUX_MMU_NOTIFIER_H
#include <linux/mm.h>
/* No user address spaces are shared with devices yet: only the names the DRM headers mention. */
struct mmu_notifier;
struct mmu_interval_notifier;
struct mmu_notifier_range;
#endif
