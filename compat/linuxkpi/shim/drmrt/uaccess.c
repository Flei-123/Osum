// SPDX-License-Identifier: GPL-2.0-only
// User-memory access of the DRM drivers. Module ioctls reach the driver with the argument already in the module's address
// space (the module ABI copies it in), so "user" memory is plain memory here; what is kept from Linux is the contract:
// the return value is the number of bytes NOT copied, an unreadable range copies nothing and clears the destination.
#include <linux/uaccess.h>
#include <linux/err.h>
#include <linux/slab.h>
#include <linux/kstrtox.h>

#define BOOL_FROM_USER_MAX 16 /* lib/kstrtox.c: kstrtobool_from_user reads at most 15 characters */
#define INT_FROM_USER_MAX 21 /* lib/kstrtox.c: kstrto*_from_user reads at most 20 characters (a 64-bit decimal) */

int lkpi_access_ok(const void __user *addr, unsigned long size)
{
	unsigned long start = (unsigned long)addr;

	if (!size)
		return 1;
	return start && start + size > start; /* NULL and wrap-around are the ranges no caller may mean */
}

unsigned long copy_from_user(void *to, const void __user *from, unsigned long n)
{
	if (!lkpi_access_ok(from, n)) {
		memset(to, 0, n);
		return n;
	}
	memcpy(to, (const void *)from, n);
	return 0;
}

unsigned long copy_to_user(void __user *to, const void *from, unsigned long n)
{
	if (!lkpi_access_ok(to, n))
		return n;
	memcpy((void *)to, from, n);
	return 0;
}

unsigned long __copy_from_user_inatomic(void *to, const void __user *from, unsigned long n)
{
	return copy_from_user(to, from, n);
}

unsigned long __copy_to_user_inatomic(void __user *to, const void *from, unsigned long n)
{
	return copy_to_user(to, from, n);
}

/* The non-temporal store is a cache hint for large copies; the result is the plain copy. */
unsigned long copy_from_user_inatomic_nontemporal(void *to, const void __user *from, unsigned long n)
{
	return copy_from_user(to, from, n);
}

void *memdup_user(const void __user *src, size_t len)
{
	void *p = kmalloc(len, GFP_KERNEL);

	if (!p)
		return ERR_PTR(-ENOMEM);
	if (copy_from_user(p, src, len)) {
		kfree(p);
		return ERR_PTR(-EFAULT);
	}
	return p;
}

void *memdup_array_user(const void __user *src, size_t n, size_t size)
{
	size_t bytes;

	if (check_mul_overflow(n, size, &bytes))
		return ERR_PTR(-EOVERFLOW);
	return memdup_user(src, bytes);
}

void *memdup_user_nul(const void __user *src, size_t len)
{
	char *p = kmalloc(len + 1, GFP_KERNEL);

	if (!p)
		return ERR_PTR(-ENOMEM);
	if (copy_from_user(p, src, len)) {
		kfree(p);
		return ERR_PTR(-EFAULT);
	}
	p[len] = '\0';
	return p;
}

int kstrtobool_from_user(const char __user *s, size_t count, bool *res)
{
	char buf[BOOL_FROM_USER_MAX];

	count = min(count, sizeof(buf) - 1);
	if (copy_from_user(buf, s, count))
		return -EFAULT;
	buf[count] = '\0';
	return kstrtobool(buf, res);
}

int kstrtoint_from_user(const char __user *s, size_t count, unsigned int base, int *res)
{
	char buf[INT_FROM_USER_MAX];

	count = min(count, sizeof(buf) - 1);
	if (copy_from_user(buf, s, count))
		return -EFAULT;
	buf[count] = '\0';
	return kstrtoint(buf, base, res);
}
