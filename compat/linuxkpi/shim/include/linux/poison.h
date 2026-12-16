/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_POISON_H
#define LKPI_LINUX_POISON_H
/* Fill bytes of the Linux memory debugging (values of the Linux ABI headers). */
#define POISON_POINTER_DELTA 0
#define LIST_POISON1 ((void *)(0x100 + POISON_POINTER_DELTA))
#define LIST_POISON2 ((void *)(0x122 + POISON_POINTER_DELTA))
#define PAGE_POISON 0xaa
#define POISON_INUSE 0x5a
#define POISON_FREE 0x6b
#define POISON_END 0xa5
#endif
