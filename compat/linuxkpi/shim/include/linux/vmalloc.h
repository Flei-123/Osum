/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_VMALLOC_H
#define LKPI_LINUX_VMALLOC_H
#include <linux/mm.h>
void *vmalloc(unsigned long size);
void *vzalloc(unsigned long size);
void vfree(const void *addr);
void *vmap(struct page **pages, unsigned int count, unsigned long flags, pgprot_t prot);
void *vmap_pfn(unsigned long *pfns, unsigned int count, pgprot_t prot);
void vunmap(const void *addr);
/* mm.h names VM_MAP with another suffix: each flag is guarded alone so both headers can be read in one unit. */
#ifndef VM_IOREMAP
#define VM_IOREMAP 0x00000001
#endif
#ifndef VM_ALLOC
#define VM_ALLOC 0x00000002
#endif
#ifndef VM_MAP
#define VM_MAP 0x00000004
#endif
#ifndef VM_USERMAP
#define VM_USERMAP 0x00000008
#endif
#ifndef VM_DMA_COHERENT
#define VM_DMA_COHERENT 0x00000010
#endif
#define VM_MAP_PUT_PAGES 0x00000200
#endif
