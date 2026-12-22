/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SEQ_FILE_H
#define LKPI_LINUX_SEQ_FILE_H
#include <linux/kernel.h>
#include <linux/fs.h>
struct seq_file { void *private; size_t size; size_t count; };
void seq_printf(struct seq_file *m, const char *fmt, ...);
void seq_puts(struct seq_file *m, const char *s);
void seq_putc(struct seq_file *m, char c);
int seq_write(struct seq_file *seq, const void *data, size_t len);
int single_open(struct file *file, int (*show)(struct seq_file *, void *), void *data);
int single_open_size(struct file *file, int (*show)(struct seq_file *, void *), void *data, size_t size);
int single_release(struct inode *inode, struct file *file);
ssize_t seq_read(struct file *file, char __user *buf, size_t size, loff_t *ppos);
loff_t seq_lseek(struct file *file, loff_t offset, int whence);
#define DEFINE_SHOW_ATTRIBUTE(__name) \
static int __name ## _open(struct inode *inode, struct file *file) \
{ \
	return single_open(file, __name ## _show, inode->i_private); \
} \
static const struct file_operations __name ## _fops = { \
	.owner = THIS_MODULE, \
	.open = __name ## _open, \
	.read = seq_read, \
	.llseek = seq_lseek, \
	.release = single_release, \
}
#define DEFINE_SHOW_STORE_ATTRIBUTE(__name) \
static int __name ## _open(struct inode *inode, struct file *file) \
{ \
	return single_open(file, __name ## _show, inode->i_private); \
} \
static const struct file_operations __name ## _fops = { \
	.owner = THIS_MODULE, \
	.open = __name ## _open, \
	.read = seq_read, \
	.write = __name ## _write, \
	.llseek = seq_lseek, \
	.release = single_release, \
}
static inline bool seq_has_overflowed(struct seq_file *m) { return m->count == m->size; }
#endif
