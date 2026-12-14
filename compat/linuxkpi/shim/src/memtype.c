// SPDX-License-Identifier: GPL-2.0-only
/*
 * Memory-type helpers of arch/x86 (mm/pat/memtype.c, kernel/cpu/mtrr) for a kernel that always has PAT:
 * write-combining comes from the page tables (ioremap_wc, pgprot_writecombine), never from MTRRs.
 */
#include "lkpi.h"
#include <linux/pgtable.h>

int arch_phys_wc_add(unsigned long base, unsigned long size)
{
	(void)base;
	(void)size;
	return 0;
}

void arch_phys_wc_del(int handle)
{
	(void)handle;
}

/* Handle 0 is "no MTRR", so there is never an MTRR index to report. */
int arch_phys_wc_index(int handle)
{
	(void)handle;
	return -1;
}

/* The kernel tracks the cache type per window itself (apic.map_range_attr), there is no separate reservation. */
int arch_io_reserve_memtype_wc(resource_size_t start, resource_size_t size)
{
	(void)start;
	(void)size;
	return 0;
}

void arch_io_free_memtype_wc(resource_size_t start, resource_size_t size)
{
	(void)start;
	(void)size;
}

static pgprot_t with_cache_bits(pgprot_t prot, unsigned long bits)
{
	return __pgprot((pgprot_val(prot) & ~_PAGE_CACHE_MASK) | bits);
}

pgprot_t pgprot_writecombine(pgprot_t prot)
{
	return with_cache_bits(prot, LKPI_PGPROT_WC);
}

pgprot_t pgprot_noncached(pgprot_t prot)
{
	return with_cache_bits(prot, LKPI_PGPROT_UC);
}

/* No memory encryption (SME/SEV) is ever enabled, so there is no C-bit to clear. */
pgprot_t pgprot_decrypted(pgprot_t prot)
{
	return prot;
}
