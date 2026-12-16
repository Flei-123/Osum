/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_IOMMU_H
#define LKPI_LINUX_IOMMU_H
#include <linux/device.h>
/* The members drivers test; the page-table ops of a domain are not part of the shim. */
struct iommu_domain {
	unsigned type;
};
#define __IOMMU_DOMAIN_PAGING	(1U << 0)
#define __IOMMU_DOMAIN_DMA_API	(1U << 1)
#define __IOMMU_DOMAIN_PT	(1U << 2)
#define __IOMMU_DOMAIN_DMA_FQ	(1U << 3)
#define __IOMMU_DOMAIN_SVA	(1U << 4)
#define __IOMMU_DOMAIN_PLATFORM	(1U << 5)
#define __IOMMU_DOMAIN_NESTED	(1U << 6)
#define IOMMU_DOMAIN_ALLOC_FLAGS ~__IOMMU_DOMAIN_DMA_FQ
#define IOMMU_DOMAIN_BLOCKED	(0U)
#define IOMMU_DOMAIN_IDENTITY	(__IOMMU_DOMAIN_PT)
#define IOMMU_DOMAIN_UNMANAGED	(__IOMMU_DOMAIN_PAGING)
#define IOMMU_DOMAIN_DMA	(__IOMMU_DOMAIN_PAGING |	\
				 __IOMMU_DOMAIN_DMA_API)
#define IOMMU_DOMAIN_DMA_FQ	(__IOMMU_DOMAIN_PAGING |	\
				 __IOMMU_DOMAIN_DMA_API |	\
				 __IOMMU_DOMAIN_DMA_FQ)
#define IOMMU_DOMAIN_SVA	(__IOMMU_DOMAIN_SVA)
#define IOMMU_DOMAIN_PLATFORM	(__IOMMU_DOMAIN_PLATFORM)
#define IOMMU_DOMAIN_NESTED	(__IOMMU_DOMAIN_NESTED)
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
/* No IOMMU in the shim (Linux !CONFIG_IOMMU_API): no device belongs to a domain. */
static inline struct iommu_domain *iommu_get_domain_for_dev(struct device *dev) { (void)dev; return NULL; }
static inline phys_addr_t iommu_iova_to_phys(struct iommu_domain *domain, dma_addr_t iova) { (void)domain; (void)iova; return 0; }
#endif
