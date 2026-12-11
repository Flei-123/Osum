/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_IOMMU_H
#define LKPI_LINUX_IOMMU_H
#include <linux/device.h>
struct iommu_domain;
#ifndef IOMMU_READ
#define IOMMU_READ (1 << 0)
#endif
#ifndef IOMMU_WRITE
#define IOMMU_WRITE (1 << 1)
#endif
#ifndef IOMMU_CACHE
#define IOMMU_CACHE (1 << 2)
#endif
#ifndef IOMMU_NOEXEC
#define IOMMU_NOEXEC (1 << 3)
#endif
#ifndef IOMMU_MMIO
#define IOMMU_MMIO (1 << 4)
#endif
#ifndef IOMMU_PRIV
#define IOMMU_PRIV (1 << 5)
#endif
#endif
