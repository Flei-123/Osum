// SPDX-License-Identifier: GPL-2.0-only
// Tests for drmrt/files.c: anon_inode fd lifecycle, refcounting, release hook, llseek and iov_iter.
#include <linux/anon_inodes.h>
#include <linux/file.h>
#include <linux/fs.h>
#include <linux/string.h>
#include "drmtest.h"

static int release_calls;
static void *released_priv;

static int test_fops_release(struct inode *inode, struct file *file)
{
	(void)inode;
	release_calls++;
	released_priv = file->private_data;
	return 0;
}

static const struct file_operations test_fops = {
	.release = test_fops_release,
};

void test_files(void)
{
	int sentinel = 0x1234;
	int fd, fd2;
	struct file *f, *f2;
	char buf[16] = { 0 };
	char out[16] = { 0 };
	struct iov_iter iter = { .count = 6, .buf = buf, .pos = 0 };

	release_calls = 0;
	released_priv = NULL;
	fd = anon_inode_getfd("test", &test_fops, &sentinel, 0);
	drmtest_check(fd >= 3, "anon_inode_getfd hands out a valid fd");
	f = fget((unsigned int)fd);
	drmtest_check(f && f->private_data == &sentinel, "fget finds the installed file with its private_data");
	f2 = get_file_active(&f);
	drmtest_check(f2 == f, "get_file_active takes a ref on a live file");
	fput(f2);
	fput(f);
	drmtest_check(release_calls == 0, "file stays alive while fd holds the initial reference");
	drmtest_check(fixed_size_llseek(f, 4, SEEK_SET, 10) == 4, "fixed_size_llseek SEEK_SET moves pos");
	drmtest_check(fixed_size_llseek(f, -2, SEEK_END, 10) == 8, "fixed_size_llseek SEEK_END computes from size");
	drmtest_check(fixed_size_llseek(f, 20, SEEK_SET, 10) == -EINVAL, "fixed_size_llseek rejects out of range");
	fput(f);
	drmtest_check(release_calls == 1 && released_priv == &sentinel, "last fput runs f_op->release and drops fd slot");
	drmtest_check(fget((unsigned int)fd) == NULL, "fget returns NULL after last fput");

	fd2 = get_unused_fd_flags(0);
	drmtest_check(fd2 == fd, "freed fd slot is reused");
	put_unused_fd((unsigned int)fd2);

	drmtest_check(copy_to_iter("abcdef", 6, &iter) == 6 && iter.count == 0, "copy_to_iter copies full buffer");
	iter.count = 6; iter.pos = 0;
	drmtest_check(!copy_from_iter_full(out, 7, &iter), "copy_from_iter_full refuses short iter");
	drmtest_check(copy_from_iter_full(out, 6, &iter) && memcmp(out, "abcdef", 6) == 0, "copy_from_iter_full copies exact bytes");
}
