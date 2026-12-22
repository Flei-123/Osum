/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_FS_H
#define LKPI_LINUX_FS_H
#include <linux/types.h>
#include <linux/list.h>
#include <linux/wait.h>
#include <linux/mutex.h>
#include <linux/err.h>
#include <linux/atomic.h>
#include <linux/semaphore.h>
#include <linux/debugfs.h>
/* The slice of the VFS a DRM file needs: the file/inode a driver's fops see, and the fops table itself. */
typedef unsigned int fmode_t;
typedef unsigned short umode_t;
typedef u32 dev_t;
#define MINORBITS 20
#define MINORMASK ((1U << MINORBITS) - 1)
#define MAJOR(dev) ((unsigned int)((dev) >> MINORBITS))
#define MINOR(dev) ((unsigned int)((dev) & MINORMASK))
#define MKDEV(major, minor) (((major) << MINORBITS) | (minor))
/* The 16-bit dev_t of the old stat ABI, which a few DRM ioctls still encode minors with. */
static inline u16 old_encode_dev(dev_t dev) { return (u16)((MAJOR(dev) << 8) | MINOR(dev)); }
struct module;
struct seq_file;
struct poll_table_struct;
struct vm_area_struct;
struct address_space;
struct dentry;
struct path;
struct fasync_struct;
struct file;
struct kiocb { struct file *ki_filp; loff_t ki_pos; };
struct iov_iter { size_t count; void *buf; size_t pos; };
static inline size_t iov_iter_count(const struct iov_iter *i) { return i->count; }
static inline void iov_iter_truncate(struct iov_iter *i, u64 count) { if (i->count > count) i->count = count; }
size_t copy_to_iter(const void *addr, size_t bytes, struct iov_iter *i);
size_t copy_from_iter(void *addr, size_t bytes, struct iov_iter *i);
bool copy_from_iter_full(void *addr, size_t bytes, struct iov_iter *i);
struct inode { unsigned long i_ino; umode_t i_mode; dev_t i_rdev; loff_t i_size; struct address_space *i_mapping; void *i_private; };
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
typedef unsigned int fop_flags_t;
struct files_struct;
typedef struct files_struct *fl_owner_t;
struct file_operations {
	struct module *owner;
	fop_flags_t fop_flags;
	int (*flush)(struct file *, fl_owner_t id);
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
/* The rest of the open(2)/stat(2) bits drivers name; the tree's own fcntl.h/stat.h are not used because the Wi-Fi and bochs builds do not have them. */
#ifndef O_RDONLY
#define O_RDONLY 00
#define O_WRONLY 01
#define O_RDWR 02
#define O_CREAT 0100
#define O_EXCL 0200
#define O_TRUNC 01000
#define O_APPEND 02000
#endif
#ifndef S_IRGRP
#define S_IRGRP 0040
#define S_IWGRP 0020
#define S_IXUSR 0100
#define S_IXGRP 0010
#define S_IROTH 0004
#define S_IWOTH 0002
#define S_IXOTH 0001
#endif
#define SEEK_SET 0
#define SEEK_CUR 1
#define SEEK_END 2
#define file_inode(f) ((f)->f_inode)
#define iminor(i) ((unsigned int)((i)->i_rdev & 0xfffff))
#define i_size_read(i) ((i)->i_size)
#define fops_get(f) (f)
#define fops_put(f) do { } while (0)
#define replace_fops(f, fops) do { (f)->f_op = (fops); } while (0)
long compat_ptr_ioctl(struct file *file, unsigned int cmd, unsigned long arg);
loff_t default_llseek(struct file *file, loff_t offset, int whence);
loff_t noop_llseek(struct file *file, loff_t offset, int whence);
loff_t no_llseek(struct file *file, loff_t offset, int whence);
loff_t generic_file_llseek(struct file *file, loff_t offset, int whence);
loff_t fixed_size_llseek(struct file *file, loff_t offset, int whence, loff_t size);
int call_mmap(struct file *file, struct vm_area_struct *vma);
int fasync_helper(int fd, struct file *filp, int on, struct fasync_struct **fapp);
void kill_fasync(struct fasync_struct **fp, int sig, int band);
struct file *filp_open(const char *name, int flags, umode_t mode);
int filp_close(struct file *filp, void *id);
#ifndef SB_KERNMOUNT
#define SB_KERNMOUNT (1UL << 22)
#endif
struct super_block;
struct fs_context;
struct file_system_type {
	const char *name;
	int fs_flags;
	int (*init_fs_context)(struct fs_context *fc);
	void (*kill_sb)(struct super_block *sb);
	struct module *owner;
	struct file_system_type *next;
};
struct file_system_type *get_fs_type(const char *name);
void kill_anon_super(struct super_block *sb);
struct inode *alloc_anon_inode(struct super_block *sb);
void iput(struct inode *inode);
struct file *file_clone_open(struct file *file);
int simple_open(struct inode *inode, struct file *file);
int register_chrdev(unsigned int major, const char *name, const struct file_operations *fops);
void unregister_chrdev(unsigned int major, const char *name);
struct folio;
struct page;
struct writeback_control;
struct address_space_operations {
	int (*writepage)(struct page *page, struct writeback_control *wbc);
	int (*write_begin)(struct file *, struct address_space *mapping, loff_t pos, unsigned len, struct folio **foliop, void **fsdata);
	int (*write_end)(struct file *, struct address_space *mapping, loff_t pos, unsigned len, unsigned copied, struct folio *folio, void *fsdata);
};
struct address_space {
	struct inode *host;
	const struct address_space_operations *a_ops;
	unsigned long flags;
	gfp_t gfp_mask;
};
#define MAX_LFS_FILESIZE ((loff_t)LLONG_MAX)
#define FOP_BUFFER_RASYNC (1 << 0)
#define FOP_BUFFER_WASYNC (1 << 1)
#define FOP_MMAP_SYNC (1 << 2)
#define FOP_DIO_PARALLEL_WRITE (1 << 3)
#define FOP_HUGE_PAGES (1 << 4)
#define FOP_UNSIGNED_OFFSET (1 << 5)
#endif
