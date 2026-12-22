// SPDX-License-Identifier: GPL-2.0-only
// Reference-counted anonymous files, descriptors, llseek, iov_iter copies and capability checks for DRM. A descriptor is the
// calling process's while its system call is served (osum/usercall.h), else one of the module's own table (in-kernel users).
#include <linux/anon_inodes.h>
#include <linux/errno.h>
#include <linux/file.h>
#include <linux/fs.h>
#include <linux/sched.h>
#include <linux/slab.h>
#include <linux/string.h>
#include <osum/usercall.h>

#define LKPI_FD_BASE 3
#define LKPI_FD_MAX 256

struct lkpi_file_alloc {
	struct file file;
	struct inode inode;
	struct address_space mapping;
	bool owned;
};

struct fd_slot {
	struct file *file;
	bool reserved;
};

static struct fd_slot fd_table[LKPI_FD_MAX];

struct file *anon_inode_getfile(const char *name, const struct file_operations *fops, void *priv, int flags)
{
	struct lkpi_file_alloc *alloc = kzalloc(sizeof(*alloc), GFP_KERNEL);

	(void)name;
	if (!alloc)
		return ERR_PTR(-ENOMEM);
	alloc->owned = true;
	alloc->inode.i_mapping = &alloc->mapping;
	alloc->mapping.host = &alloc->inode;
	alloc->file.f_op = fops;
	alloc->file.private_data = priv;
	alloc->file.f_flags = (unsigned int)flags;
	alloc->file.f_inode = &alloc->inode;
	alloc->file.f_mapping = &alloc->mapping;
	atomic_long_set(&alloc->file.f_count, 1);
	return &alloc->file;
}

int get_unused_fd_flags(unsigned int flags)
{
	unsigned int i;

	if (lkpi_user_context())
		return lkpi_user_fd_reserve(flags);
	for (i = LKPI_FD_BASE; i < LKPI_FD_MAX; i++) {
		if (!fd_table[i].reserved && !fd_table[i].file) {
			fd_table[i].reserved = true;
			return (int)i;
		}
	}
	return -EMFILE;
}

void put_unused_fd(unsigned int fd)
{
	if (lkpi_user_context()) {
		lkpi_user_fd_drop(fd);
		return;
	}
	if (fd < LKPI_FD_MAX && fd_table[fd].reserved && !fd_table[fd].file)
		fd_table[fd].reserved = false;
}

void fd_install(unsigned int fd, struct file *file)
{
	if (lkpi_user_context()) {
		/* The descriptor takes the caller's reference; without one (closed meanwhile) the file goes. */
		if (lkpi_user_fd_bind(fd, file))
			fput(file);
		return;
	}
	if (fd >= LKPI_FD_MAX)
		return;
	fd_table[fd].file = file;
	fd_table[fd].reserved = false;
}

int close_fd(unsigned int fd)
{
	struct file *file;

	if (fd >= LKPI_FD_MAX || !fd_table[fd].file)
		return -EBADF;
	file = fd_table[fd].file;
	fd_table[fd].file = NULL;
	fput(file);
	return 0;
}

int anon_inode_getfd(const char *name, const struct file_operations *fops, void *priv, int flags)
{
	struct file *file;
	int fd = get_unused_fd_flags((unsigned int)flags);

	if (fd < 0)
		return fd;
	file = anon_inode_getfile(name, fops, priv, flags);
	if (IS_ERR(file)) {
		put_unused_fd((unsigned int)fd);
		return (int)PTR_ERR(file);
	}
	fd_install((unsigned int)fd, file);
	return fd;
}

struct file *get_file(struct file *f)
{
	if (f)
		atomic_long_inc(&f->f_count);
	return f;
}

struct file *get_file_active(struct file **f)
{
	struct file *cur = f ? *f : NULL;

	if (!cur || atomic_long_read(&cur->f_count) <= 0)
		return NULL;
	atomic_long_inc(&cur->f_count);
	return cur;
}

struct file *fget(unsigned int fd)
{
	struct file *file;

	if (lkpi_user_context()) {
		file = lkpi_user_fd_file(fd);
		return file ? get_file(file) : NULL;
	}
	if (fd >= LKPI_FD_MAX || !fd_table[fd].file)
		return NULL;
	return get_file(fd_table[fd].file);
}

void fput(struct file *f)
{
	struct lkpi_file_alloc *alloc;
	unsigned int i;

	if (!f)
		return;
	if (!atomic_long_dec_and_test(&f->f_count))
		return;
	for (i = 0; i < LKPI_FD_MAX; i++) {
		if (fd_table[i].file == f)
			fd_table[i].file = NULL;
	}
	if (f->f_op && f->f_op->release)
		f->f_op->release(f->f_inode, f);
	alloc = container_of(f, struct lkpi_file_alloc, file);
	if (alloc->owned)
		kfree(alloc);
}

struct file *file_clone_open(struct file *file)
{
	struct file *clone = anon_inode_getfile("clone", file->f_op, NULL, (int)file->f_flags);
	int ret;

	if (IS_ERR(clone))
		return clone;
	*clone->f_inode = *file->f_inode;
	ret = file->f_op->open ? file->f_op->open(clone->f_inode, clone) : 0;
	if (!ret)
		return clone;
	/* Never opened: release() must not run. */
	clone->f_op = NULL;
	fput(clone);
	return ERR_PTR(ret);
}

struct fd fdget(unsigned int fd)
{
	struct file *f = fget(fd);
	struct fd out = { .word = f ? ((unsigned long)f | 1UL) : 0UL };

	return out;
}

void fdput(struct fd f)
{
	if (f.word & 1UL)
		fput((struct file *)(f.word & ~3UL));
}

loff_t noop_llseek(struct file *file, loff_t offset, int whence)
{
	(void)offset;
	(void)whence;
	return file ? file->f_pos : 0;
}

loff_t fixed_size_llseek(struct file *file, loff_t offset, int whence, loff_t size)
{
	loff_t next;

	if (!file)
		return -EINVAL;
	switch (whence) {
	case SEEK_SET: next = offset; break;
	case SEEK_CUR: next = file->f_pos + offset; break;
	case SEEK_END: next = size + offset; break;
	default: return -EINVAL;
	}
	if (next < 0 || next > size)
		return -EINVAL;
	file->f_pos = next;
	return next;
}

loff_t default_llseek(struct file *file, loff_t offset, int whence)
{
	loff_t size = (file && file->f_inode) ? file->f_inode->i_size : MAX_LFS_FILESIZE;

	return fixed_size_llseek(file, offset, whence, size);
}

long compat_ptr_ioctl(struct file *file, unsigned int cmd, unsigned long arg)
{
	if (!file || !file->f_op || !file->f_op->unlocked_ioctl)
		return -ENOIOCTLCMD;
	return file->f_op->unlocked_ioctl(file, cmd, arg);
}

int call_mmap(struct file *file, struct vm_area_struct *vma)
{
	if (!file || !file->f_op || !file->f_op->mmap)
		return -ENODEV;
	return file->f_op->mmap(file, vma);
}

size_t copy_to_iter(const void *addr, size_t bytes, struct iov_iter *i)
{
	size_t n;

	if (!i || !addr)
		return 0;
	n = bytes < i->count ? bytes : i->count;
	if (i->buf && n)
		memcpy((u8 *)i->buf + i->pos, addr, n);
	i->pos += n;
	i->count -= n;
	return n;
}

size_t copy_from_iter(void *addr, size_t bytes, struct iov_iter *i)
{
	size_t n;

	if (!i || !addr)
		return 0;
	n = bytes < i->count ? bytes : i->count;
	if (i->buf && n)
		memcpy(addr, (const u8 *)i->buf + i->pos, n);
	i->pos += n;
	i->count -= n;
	return n;
}

bool copy_from_iter_full(void *addr, size_t bytes, struct iov_iter *i)
{
	if (!i || i->count < bytes)
		return false;
	return copy_from_iter(addr, bytes, i) == bytes;
}

bool capable(int cap)
{
	(void)cap;
	return true;
}

bool perfmon_capable(void)
{
	return true;
}
