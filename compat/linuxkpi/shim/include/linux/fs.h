/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_FS_H
#define LKPI_LINUX_FS_H
#include <linux/types.h>
#include <linux/list.h>
#include <linux/wait.h>
#include <linux/mutex.h>
#include <linux/err.h>
#include <linux/atomic.h>
/* The slice of the VFS a DRM file needs: the file/inode a driver's fops see, and the fops table itself. */
typedef unsigned int fmode_t;
typedef unsigned short umode_t;
typedef u32 dev_t;
struct module;
struct seq_file;
struct poll_table_struct;
struct vm_area_struct;
struct address_space;
struct dentry;
struct fasync_struct;
struct file;
struct kiocb { struct file *ki_filp; loff_t ki_pos; };
struct iov_iter { size_t count; };
static inline size_t iov_iter_count(const struct iov_iter *i) { return i->count; }
static inline void iov_iter_truncate(struct iov_iter *i, u64 count) { if (i->count > count) i->count = count; }
size_t copy_to_iter(const void *addr, size_t bytes, struct iov_iter *i);
size_t copy_from_iter(void *addr, size_t bytes, struct iov_iter *i);
struct inode { umode_t i_mode; dev_t i_rdev; loff_t i_size; struct address_space *i_mapping; void *i_private; };
struct file {
	const struct file_operations *f_op;
	void *private_data;
	unsigned int f_flags;
	fmode_t f_mode;
	loff_t f_pos;
	struct inode *f_inode;
	struct address_space *f_mapping;
	atomic_long_t f_count;
};
struct file_operations {
	struct module *owner;
	loff_t (*llseek)(struct file *, loff_t, int);
	ssize_t (*read)(struct file *, char __user *, size_t, loff_t *);
	ssize_t (*write)(struct file *, const char __user *, size_t, loff_t *);
	ssize_t (*read_iter)(struct kiocb *, struct iov_iter *);
	ssize_t (*write_iter)(struct kiocb *, struct iov_iter *);
	__poll_t (*poll)(struct file *, struct poll_table_struct *);
	long (*unlocked_ioctl)(struct file *, unsigned int, unsigned long);
	long (*compat_ioctl)(struct file *, unsigned int, unsigned long);
	int (*mmap)(struct file *, struct vm_area_struct *);
	int (*open)(struct inode *, struct file *);
	int (*release)(struct inode *, struct file *);
	int (*fasync)(int, struct file *, int);
	unsigned long (*get_unmapped_area)(struct file *, unsigned long, unsigned long, unsigned long, unsigned long);
	void (*show_fdinfo)(struct seq_file *m, struct file *f);
};
#define FMODE_READ 0x1
#define FMODE_WRITE 0x2
#define O_ACCMODE 03
#define O_NONBLOCK 04000
#define O_CLOEXEC 02000000
#define S_IFCHR 0020000
#define S_IFREG 0100000
#define S_IRUSR 0400
#define S_IWUSR 0200
#define S_IRUGO 0444
#define S_IWUGO 0222
#define SEEK_SET 0
#define SEEK_CUR 1
#define SEEK_END 2
#define file_inode(f) ((f)->f_inode)
#define iminor(i) ((unsigned int)((i)->i_rdev & 0xfffff))
#define i_size_read(i) ((i)->i_size)
#define fops_get(f) (f)
#define fops_put(f) do { } while (0)
long compat_ptr_ioctl(struct file *file, unsigned int cmd, unsigned long arg);
loff_t noop_llseek(struct file *file, loff_t offset, int whence);
loff_t no_llseek(struct file *file, loff_t offset, int whence);
loff_t generic_file_llseek(struct file *file, loff_t offset, int whence);
int fasync_helper(int fd, struct file *filp, int on, struct fasync_struct **fapp);
void kill_fasync(struct fasync_struct **fp, int sig, int band);
struct file *filp_open(const char *name, int flags, umode_t mode);
int filp_close(struct file *filp, void *id);
#endif
