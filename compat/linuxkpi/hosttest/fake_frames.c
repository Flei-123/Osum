// SPDX-License-Identifier: GPL-2.0-only
/* The pool is a shared memory file, so a page can appear at a second address: a window shows the pages themselves. */
#include <osum/osum_if.h>
#include "fake_frames.h"

typedef unsigned char u8;
typedef unsigned long long u64;

#define PAGE 4096ULL
#define POOL_FRAMES 8192ULL
#define MAX_RUNS 64
#define MAX_RUN_FRAMES 1024ULL
#define MAX_WINDOWS 256
#define SYS_MMAP 9L
#define SYS_MUNMAP 11L
#define SYS_FTRUNCATE 77L
#define SYS_MEMFD_CREATE 319L
#define PROT_NONE 0L
#define PROT_READ_WRITE 3L
#define MAP_SHARED_FIXED 0x11L
#define MAP_PRIVATE_ANONYMOUS_NORESERVE 0x4022L

struct run {
	u64 addr;
	u64 frames;
};

/* An address in here is the "physical" address of its frame. */
static u8 pool[POOL_FRAMES * PAGE] __attribute__((aligned(4096)));
static struct run runs[MAX_RUNS];
static struct run windows[MAX_WINDOWS];
static u8 taken[POOL_FRAMES];
static u64 denied;
static long pool_fd = -1;

static long syscall6(long nr, long a, long b, long c, long d, long e, long f)
{
	register long r10 __asm__("r10") = d;
	register long r8 __asm__("r8") = e;
	register long r9 __asm__("r9") = f;
	long ret;

	__asm__ volatile("syscall" : "=a"(ret) : "0"(nr), "D"(a), "S"(b), "d"(c), "r"(r10), "r"(r8), "r"(r9)
			 : "rcx", "r11", "memory");
	return ret;
}

static int back_pool(void)
{
	pool_fd = syscall6(SYS_MEMFD_CREATE, (long)"frames", 0, 0, 0, 0, 0);
	if (pool_fd < 0 || syscall6(SYS_FTRUNCATE, pool_fd, sizeof(pool), 0, 0, 0, 0) < 0)
		return 0;
	return syscall6(SYS_MMAP, (long)pool, sizeof(pool), PROT_READ_WRITE, MAP_SHARED_FIXED, pool_fd, 0) == (long)pool;
}

int fake_frames_reset(void)
{
	int i;

	for (i = 0; i < MAX_RUNS; i++)
		runs[i].addr = runs[i].frames = 0;
	for (i = 0; i < MAX_WINDOWS; i++) {
		if (windows[i].frames)
			k_vunmap(windows[i].addr);
	}
	for (i = 0; i < (int)POOL_FRAMES; i++)
		taken[i] = 0;
	denied = 0;
	return pool_fd >= 0 || back_pool();
}

static u64 total(const struct run *table, int count)
{
	u64 frames = 0;
	int i;

	for (i = 0; i < count; i++)
		frames += table[i].frames;
	return frames;
}

u64 fake_frames_open(void)
{
	return total(runs, MAX_RUNS);
}

u64 fake_frames_windows(void)
{
	return total(windows, MAX_WINDOWS);
}

u64 fake_frames_denied(void)
{
	return denied;
}

static struct run *free_slot(struct run *table, int count)
{
	int i;

	for (i = 0; i < count; i++) {
		if (!table[i].frames)
			return &table[i];
	}
	return 0;
}

/* Freed frames are handed out again, like the kernel's allocator: lifetime tests run far longer than the pool is large. */
static u64 find_gap(u64 count)
{
	u64 start = 0, i;

	for (i = 0; i < POOL_FRAMES; i++) {
		if (taken[i])
			start = i + 1;
		else if (i + 1 - start == count)
			return start;
	}
	return POOL_FRAMES;
}

static void mark(u64 addr, u64 count, u8 value)
{
	u64 first = (addr - (u64)pool) / PAGE, i;

	for (i = 0; i < count; i++)
		taken[first + i] = value;
}

u64 k_frames(u64 count)
{
	struct run *run = free_slot(runs, MAX_RUNS);
	u64 first, i;

	if (!run || count == 0 || count > MAX_RUN_FRAMES)
		return 0;
	first = find_gap(count);
	if (first == POOL_FRAMES)
		return 0;
	run->addr = (u64)pool + first * PAGE;
	run->frames = count;
	for (i = 0; i < count * PAGE; i++)
		((volatile u8 *)run->addr)[i] = 0;
	mark(run->addr, count, 1);
	return run->addr;
}

void k_frames_free(u64 addr, u64 count)
{
	int i;

	for (i = 0; i < MAX_RUNS; i++) {
		if (runs[i].frames == count && runs[i].addr == addr && count) {
			mark(addr, count, 0);
			runs[i].frames = 0;
			return;
		}
	}
	denied++;
}

static int owned(u64 frame)
{
	int i;

	for (i = 0; i < MAX_RUNS; i++) {
		if (frame >= runs[i].addr && frame < runs[i].addr + runs[i].frames * PAGE)
			return frame % PAGE == 0;
	}
	return 0;
}

u64 k_vmap(const u64 *frames, u64 count, u64 attr)
{
	struct run *window = free_slot(windows, MAX_WINDOWS);
	long base;
	u64 i;

	for (i = 0; i < count && owned(frames[i]); i++)
		;
	if (!window || !count || i < count || attr > OSUM_IOREMAP_WB) {
		denied++;
		return 0;
	}
	base = syscall6(SYS_MMAP, 0, (long)(count * PAGE), PROT_NONE, MAP_PRIVATE_ANONYMOUS_NORESERVE, -1, 0);
	if (base < 0)
		return 0;
	window->addr = (u64)base;
	window->frames = count;
	for (i = 0; i < count; i++) {
		if (syscall6(SYS_MMAP, base + (long)(i * PAGE), PAGE, PROT_READ_WRITE, MAP_SHARED_FIXED, pool_fd,
			     (long)(frames[i] - (u64)pool)) < 0) {
			k_vunmap(window->addr);
			return 0;
		}
	}
	return window->addr;
}

u64 k_vunmap(u64 addr)
{
	int i;

	for (i = 0; i < MAX_WINDOWS; i++) {
		if (windows[i].frames && windows[i].addr == addr) {
			syscall6(SYS_MUNMAP, (long)addr, (long)(windows[i].frames * PAGE), 0, 0, 0, 0);
			windows[i].frames = 0;
			return 0;
		}
	}
	denied++;
	return 1;
}
