/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_ANON_INODES_H
#define LKPI_LINUX_ANON_INODES_H
#include <linux/fs.h>
struct file *anon_inode_getfile(const char *name, const struct file_operations *fops, void *priv, int flags);
int anon_inode_getfd(const char *name, const struct file_operations *fops, void *priv, int flags);
#endif
