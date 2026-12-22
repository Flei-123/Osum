// SPDX-License-Identifier: GPL-2.0-only
// The kernel's side of shim/drmrt/user_call.c for the host tests: no system call is ever being served here (the routing itself
// is tested in QEMU, gate drmfiles).
#include <linux/types.h>
#include <osum/usercall.h>

unsigned long long k_drm_uaccess(unsigned long long to, unsigned long long from, unsigned long long n, unsigned long long to_user)
{
	(void)to;
	(void)from;
	(void)n;
	(void)to_user;
	return LKPI_NO_USER;
}

unsigned long long k_drm_fd(unsigned long long op, unsigned long long a, unsigned long long b)
{
	(void)op;
	(void)a;
	(void)b;
	return 0;
}
