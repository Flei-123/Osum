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
typedef struct { unsigned long pte; } pte_t;
#ifndef _PAGE_PWT
#define _PAGE_PWT (1UL << 3)
#endif
#ifndef _PAGE_PCD
#define _PAGE_PCD (1UL << 4)
#endif
#ifndef _PAGE_PSE
#define _PAGE_PSE (1UL << 7)
#endif
#ifndef _PAGE_PAT
#define _PAGE_PAT (1UL << 7)
#endif
#ifndef _PAGE_PAT_LARGE
#define _PAGE_PAT_LARGE (1UL << 12)
#endif
#ifndef _PAGE_CACHE_MASK
#define _PAGE_CACHE_MASK (_PAGE_PWT | _PAGE_PCD | _PAGE_PAT)
#endif
#ifndef _PAGE_PRESENT
#define _PAGE_PRESENT (1UL << 0)
#endif
#ifndef _PAGE_RW
#define _PAGE_RW (1UL << 1)
#endif
#ifndef _PAGE_USER
#define _PAGE_USER (1UL << 2)
#endif
#ifndef _PAGE_ACCESSED
#define _PAGE_ACCESSED (1UL << 5)
#endif
#ifndef _PAGE_DIRTY
#define _PAGE_DIRTY (1UL << 6)
#endif
#endif
