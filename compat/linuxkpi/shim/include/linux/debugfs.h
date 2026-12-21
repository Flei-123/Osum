/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_DEBUGFS_H
#define LKPI_LINUX_DEBUGFS_H
#include <linux/kernel.h>
#include <linux/atomic.h>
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
/* No debugfs tree: creation returns ERR_PTR(-ENODEV) like Linux built without CONFIG_DEBUG_FS (sysfs.c). */
struct dentry *debugfs_create_dir(const char *name, struct dentry *parent);
struct dentry *debugfs_create_file(const char *name, umode_t mode, struct dentry *parent, void *data,
				   const struct file_operations *fops);
void debugfs_create_file_size(const char *name, umode_t mode, struct dentry *parent, void *data,
			      const struct file_operations *fops, loff_t file_size);
void debugfs_create_atomic_t(const char *name, umode_t mode, struct dentry *parent, atomic_t *value);
void debugfs_create_bool(const char *name, umode_t mode, struct dentry *parent, bool *value);
struct dentry *debugfs_create_file_unsafe(const char *name, umode_t mode, struct dentry *parent, void *data,
					  const struct file_operations *fops);
void debugfs_remove(struct dentry *dentry);
#define DEFINE_SIMPLE_ATTRIBUTE(__fops, __get, __set, __fmt) DEFINE_DEBUGFS_ATTRIBUTE(__fops, __get, __set, __fmt)
#endif
