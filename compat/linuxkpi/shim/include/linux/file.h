/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_FILE_H
#define LKPI_LINUX_FILE_H
#include <linux/fs.h>
#include <linux/uaccess.h>
struct file *fget(unsigned int fd);
struct file *get_file(struct file *f);
struct file *get_file_active(struct file **f);
void fput(struct file *f);
int get_unused_fd_flags(unsigned int flags);
void put_unused_fd(unsigned int fd);
void fd_install(unsigned int fd, struct file *file);
int close_fd(unsigned int fd);
/* Linux 6.12 keeps the file pointer and a "must fput" flag in one word. */
struct fd { unsigned long word; };
struct fd fdget(unsigned int fd);
void fdput(struct fd f);
#define fd_file(f) ((struct file *)((f).word & ~3UL))
#include <linux/cleanup.h>
#define fd_empty(f) (!fd_file(f))
DEFINE_CLASS(fd, struct fd, fdput(_T), fdget(fd), int fd)
#endif
