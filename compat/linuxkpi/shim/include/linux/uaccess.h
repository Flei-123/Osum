/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_UACCESS_H
#define LKPI_LINUX_UACCESS_H
#include <linux/kernel.h>
#include <linux/string.h>
/* Both return the number of bytes NOT copied, like Linux. The runtime validates the user range. */
unsigned long copy_from_user(void *to, const void __user *from, unsigned long n);
unsigned long copy_to_user(void __user *to, const void *from, unsigned long n);
int lkpi_access_ok(const void __user *addr, unsigned long size);
#define access_ok(addr, size) lkpi_access_ok((const void __user *)(addr), (size))
#define __copy_from_user(to, from, n) copy_from_user(to, from, n)
#define __copy_to_user(to, from, n) copy_to_user(to, from, n)
#define get_user(x, ptr) ({ __typeof__(*(ptr)) __gu; int __err = copy_from_user(&__gu, (ptr), sizeof(__gu)) ? -EFAULT : 0; if (!__err) (x) = __gu; __err; })
#define put_user(x, ptr) ({ __typeof__(*(ptr)) __pu = (x); copy_to_user((ptr), &__pu, sizeof(__pu)) ? -EFAULT : 0; })
#define __get_user(x, ptr) get_user(x, ptr)
#define __put_user(x, ptr) put_user(x, ptr)
#endif
