/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_DEBUGFS_H
#define LKPI_LINUX_DEBUGFS_H
#include <linux/kernel.h>
struct inode;
struct dentry {
	struct inode *d_inode;
	struct dentry *d_parent;
};
static inline struct inode *d_inode(const struct dentry *dentry) { return dentry->d_inode; }
struct debugfs_reg32 { char *name; unsigned long offset; };
struct debugfs_regset32 { const struct debugfs_reg32 *regs; int nregs; void __iomem *base; struct device *dev; };
void debugfs_print_regs32(struct seq_file *s, const struct debugfs_reg32 *regs, int nregs, void __iomem *base, char *prefix);
struct file_operations;
/* The attribute fops of a debugfs file: no debugfs tree here, so only the table that names the callbacks exists. */
#define DEFINE_DEBUGFS_ATTRIBUTE(__fops, __get, __set, __fmt) static const struct file_operations __fops = { .owner = THIS_MODULE }
#define DEFINE_DEBUGFS_ATTRIBUTE_SIGNED(__fops, __get, __set, __fmt) DEFINE_DEBUGFS_ATTRIBUTE(__fops, __get, __set, __fmt)
struct debugfs_blob_wrapper {
	void *data;
	unsigned long size;
};
#define DEFINE_SIMPLE_ATTRIBUTE(__fops, __get, __set, __fmt) DEFINE_DEBUGFS_ATTRIBUTE(__fops, __get, __set, __fmt)
#endif
