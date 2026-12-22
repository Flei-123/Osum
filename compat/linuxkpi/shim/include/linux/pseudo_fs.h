/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PSEUDO_FS_H
#define LKPI_LINUX_PSEUDO_FS_H
#include <linux/fs_context.h>
struct pseudo_fs_context { unsigned long magic; };
struct pseudo_fs_context *init_pseudo(struct fs_context *fc, unsigned long magic);
#endif
