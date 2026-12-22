/* SPDX-License-Identifier: GPL-2.0-only */
/* What the running /dev/dri system call offers the module: the caller's memory and descriptors (drmrt/user_call.c). */
#ifndef OSUM_USERCALL_H
#define OSUM_USERCALL_H

#define LKPI_USER_COPIED 0
#define LKPI_USER_FAULT 1
/* No system call is being served (probe, in-kernel clients): the pointers are kernel memory, the files are module files. */
#define LKPI_NO_USER 2

int lkpi_user_copy(void *to, const void *from, unsigned long n, int to_user);
int lkpi_user_context(void);
/* The next four need lkpi_user_context(). reserve: a descriptor number or a negative errno. */
int lkpi_user_fd_reserve(unsigned int flags);
int lkpi_user_fd_bind(unsigned int fd, void *file);
void lkpi_user_fd_drop(unsigned int fd);
/* The struct file behind a descriptor of the caller, NULL when it is not one of this module. */
void *lkpi_user_fd_file(unsigned int fd);

#endif
