// SPDX-License-Identifier: GPL-2.0-only
// Freestanding runtime of the shim host tests (include once per test binary): raw write/exit syscalls, the memory
// functions gcc emits calls to, a counting arena for kzalloc/kfree, and the pass/fail bookkeeping.
#ifndef LKPI_HOSTRT_H
#define LKPI_HOSTRT_H
#include <linux/kernel.h>

#define HOSTRT_ARENA_BYTES (1024 * 1024)

static long sys_write(int fd, const void *buf, unsigned long len)
{
	long rc;

	__asm__ volatile("syscall" : "=a"(rc) : "0"(1L), "D"((long)fd), "S"(buf), "d"(len) : "rcx", "r11", "memory");
	return rc;
}

static void out(const char *s)
{
	unsigned long n = 0;

	while (s[n])
		n++;
	sys_write(1, s, n);
}

static void out_num(unsigned long v)
{
	char buf[24];
	int i = sizeof(buf) - 1;

	buf[i] = 0;
	do {
		buf[--i] = '0' + v % 10;
		v /= 10;
	} while (v);
	out(buf + i);
}

void *memset(void *dst, int c, size_t n)
{
	unsigned char *p = dst;

	while (n--)
		*p++ = (unsigned char)c;
	return dst;
}

void *memcpy(void *dst, const void *src, size_t n)
{
	unsigned char *d = dst;
	const unsigned char *s = src;

	while (n--)
		*d++ = *s++;
	return dst;
}

static unsigned char hostrt_arena[HOSTRT_ARENA_BYTES] __attribute__((aligned(16)));
static size_t hostrt_used;
static long allocs_live;

void *kzalloc(size_t size, gfp_t flags)
{
	void *p;

	(void)flags;
	size = (size + 15) & ~15UL;
	if (hostrt_used + size > HOSTRT_ARENA_BYTES)
		return NULL;
	p = hostrt_arena + hostrt_used;
	hostrt_used += size;
	allocs_live++;
	return memset(p, 0, size);
}

void kfree(const void *ptr)
{
	if (ptr)
		allocs_live--;
}

static int passed, failed;

static void check(bool cond, const char *prefix, const char *name)
{
	out(prefix);
	out(name);
	out(cond ? " ok\n" : " FAIL\n");
	if (cond)
		passed++;
	else
		failed++;
}

/* A test that selects its cases by command line defines HOSTRT_WITH_ARGS; _start passes them to both kinds. */
#ifdef HOSTRT_WITH_ARGS
int harness_main(long argc, char **argv);
#else
int harness_main(void);
#endif

// The stack is 16-byte aligned before the call, like the System V entry the compiler assumes.
__attribute__((naked)) void _start(void)
{
	__asm__ volatile("xor %ebp, %ebp\n\tmov (%rsp), %rdi\n\tlea 8(%rsp), %rsi\n\tand $-16, %rsp\n\tcall harness_main\n\tmov %eax, %edi\n\tmov $231, %eax\n\tsyscall");
}
#endif
