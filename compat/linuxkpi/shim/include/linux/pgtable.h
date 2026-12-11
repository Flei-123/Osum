/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PGTABLE_H
#define LKPI_LINUX_PGTABLE_H
#include <linux/types.h>
#include <asm/processor.h>
typedef struct { unsigned long pgprot; } pgprot_t;
#define pgprot_val(x) ((x).pgprot)
#define __pgprot(x) ((pgprot_t){ (x) })
/* PAT/PCD/PWT bits of the x86 page table entry; the runtime maps them when it builds a user mapping. */
#define LKPI_PGPROT_WC 0x08UL
#define LKPI_PGPROT_UC 0x18UL
/* Kernel mappings are plain write-back here: the runtime only distinguishes the cache attribute bits above. */
#define PAGE_KERNEL __pgprot(0)
#define PAGE_KERNEL_IO __pgprot(0)
pgprot_t pgprot_writecombine(pgprot_t prot);
pgprot_t pgprot_noncached(pgprot_t prot);
pgprot_t pgprot_decrypted(pgprot_t prot);
#endif
