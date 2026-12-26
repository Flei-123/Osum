// SPDX-License-Identifier: GPL-2.0-only
/* The hash pin is the kernel's job (bus/drvfw.fi, gated there): this store serves by name and size only. */
#include <osum/osum_if.h>
#include "fake_fwstore.h"

#define SYS_READ 0L
#define SYS_OPEN 2L
#define SYS_CLOSE 3L
#define PATH_BYTES 512

static const char *store;

void fake_fwstore_dir(const char *dir)
{
	store = dir;
}

static long syscall3(long nr, long a, long b, long c)
{
	long ret;

	__asm__ volatile("syscall" : "=a"(ret) : "0"(nr), "D"(a), "S"(b), "d"(c) : "rcx", "r11", "memory");
	return ret;
}

static int join(char *out, const char *dir, const char *name)
{
	unsigned int n = 0;

	while (*dir && n < PATH_BYTES - 2)
		out[n++] = *dir++;
	out[n++] = '/';
	while (*name && *name != '/' && n < PATH_BYTES - 1)
		out[n++] = *name++;
	out[n] = 0;
	return *dir == 0 && *name == 0;
}

unsigned long long k_fwreq(const char *name, const unsigned char *hash, unsigned long long dst, unsigned long long cap)
{
	char path[PATH_BYTES];
	unsigned long long size = 0;
	long fd, got = 1;

	(void)hash;
	if (!store || !join(path, store, name))
		return 0;
	fd = syscall3(SYS_OPEN, (long)path, 0, 0);
	if (fd < 0)
		return 0;
	while (got > 0 && size < cap) {
		got = syscall3(SYS_READ, fd, (long)(dst + size), (long)(cap - size));
		if (got > 0)
			size += (unsigned long long)got;
	}
	syscall3(SYS_CLOSE, fd, 0, 0);
	return got < 0 ? 0 : size;
}
