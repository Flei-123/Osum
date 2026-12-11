/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_VMALLOC_H
#define LKPI_LINUX_VMALLOC_H
#include <linux/mm.h>
void *vmalloc(unsigned long size);
void *vzalloc(unsigned long size);
void vfree(const void *addr);
#ifndef VM_IOREMAP
#define VM_IOREMAP 0x00000001
#define VM_ALLOC 0x00000002
#define VM_MAP 0x00000004
#define VM_USERMAP 0x00000008
#define VM_DMA_COHERENT 0x00000010
#endif
#define VM_MAP_PUT_PAGES 0x00000200
#endif
