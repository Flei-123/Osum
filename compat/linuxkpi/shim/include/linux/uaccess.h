/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_UACCESS_H
#define LKPI_LINUX_UACCESS_H
#include <linux/kernel.h>
#include <linux/string.h>
/* Both return the number of bytes NOT copied, like Linux. The runtime validates the user range. */
unsigned long copy_from_user(void *to, const void __user *from, unsigned long n);
unsigned long copy_to_user(void __user *to, const void *from, unsigned long n);
int lkpi_access_ok(const void __user *addr, unsigned long size);
unsigned long __copy_from_user_inatomic(void *to, const void __user *from, unsigned long n);
unsigned long __copy_to_user_inatomic(void __user *to, const void *from, unsigned long n);
unsigned long copy_from_user_inatomic_nontemporal(void *to, const void __user *from, unsigned long n);
#include <linux/highuid.h>
void *memdup_user(const void __user *src, size_t len);
void *memdup_array_user(const void __user *src, size_t n, size_t size);
void *memdup_user_nul(const void __user *src, size_t len);
int kstrtobool_from_user(const char __user *s, size_t count, bool *res);
int kstrtoint_from_user(const char __user *s, size_t count, unsigned int base, int *res);
#define access_ok(addr, size) lkpi_access_ok((const void __user *)(addr), (size))
/* No LAM/TBI on the x86_64 targets: user pointers carry no tag bits. */
#define untagged_addr(addr) (addr)
#define __copy_from_user(to, from, n) copy_from_user(to, from, n)
#define __copy_to_user(to, from, n) copy_to_user(to, from, n)
#define get_user(x, ptr) ({ __typeof__(*(ptr)) __gu; int __err = copy_from_user(&__gu, (ptr), sizeof(__gu)) ? -EFAULT : 0; if (!__err) (x) = __gu; __err; })
#define put_user(x, ptr) ({ __typeof__(*(ptr)) __pu = (x); copy_to_user((ptr), &__pu, sizeof(__pu)) ? -EFAULT : 0; })
#define __get_user(x, ptr) get_user(x, ptr)
#define __put_user(x, ptr) put_user(x, ptr)
#define user_access_begin(ptr, len) access_ok(ptr, len)
#define user_read_access_begin(ptr, len) access_ok(ptr, len)
#define user_write_access_begin(ptr, len) access_ok(ptr, len)
#define user_access_end() do { } while (0)
#define user_read_access_end() do { } while (0)
#define user_write_access_end() do { } while (0)
#define unsafe_get_user(x, ptr, label) do { if (get_user(x, ptr)) goto label; } while (0)
#define unsafe_put_user(x, ptr, label) do { if (put_user(x, ptr)) goto label; } while (0)
#define unsafe_copy_to_user(to, from, n, label) do { if (copy_to_user(to, from, n)) goto label; } while (0)
#define unsafe_copy_from_user(to, from, n, label) do { if (copy_from_user(to, from, n)) goto label; } while (0)
#endif
