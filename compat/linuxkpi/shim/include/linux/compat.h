/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_COMPAT_H
#define LKPI_LINUX_COMPAT_H
#include <linux/types.h>
/* 32-bit user pointers: ioctl structs of 32-bit clients carry these. */
typedef u32 compat_uptr_t;
#define compat_ptr(uptr) ((void __user *)(unsigned long)(uptr))
#endif
