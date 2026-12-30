// SPDX-License-Identifier: GPL-2.0-only
// Client lifetimes on i915: open, set up what Mesa sets up, draw, close. The module heap must fall back to the same floor
// after the last lifetimes as after the first ones; kmalloc arenas are a fixed supply, so any growth ends in a reboot.
#include <osum/osum_if.h>
#include "fake_files.h"
#include "gem_leak.h"

typedef unsigned int u32;
typedef unsigned long long u64;
typedef long long s64;

#define PAGE 4096U
/* Lifetimes before the baseline: first use fills caches and grows tables that stay. */
#define WARMUP 50
#define LIFETIMES 1000
#define NAP_NS 2000000
/* i915 lets go of closed clients in batches, when later work retires theirs: the heap is a sawtooth, so only its floor
 * says anything. A window is long enough to see the floor; a leak lifts it from the first window to the last. */
#define WINDOW 250
#define BATCH_END 0x05000000U

#define IOCTL_GEM_CREATE 0xC010645BU
#define IOCTL_GEM_MMAP_OFFSET 0xC0206464U
#define IOCTL_GEM_CLOSE 0x40086409U
#define IOCTL_GEM_EXECBUFFER2 0x40406469U
#define IOCTL_GEM_CONTEXT_CREATE 0xC008646DU
#define IOCTL_GEM_CONTEXT_DESTROY 0x4008646EU
#define IOCTL_GEM_VM_CREATE 0xC010647AU
#define IOCTL_GEM_VM_DESTROY 0x4010647BU
#define IOCTL_SYNCOBJ_CREATE 0xC00864BFU
#define IOCTL_SYNCOBJ_DESTROY 0xC00864C0U
#define IOCTL_PRIME_HANDLE_TO_FD 0xC00C642DU
#define MMAP_OFFSET_WB 2ULL
#define PRIME_RDWR_CLOEXEC 0x80002U

struct gem_create { u64 size; u32 handle; u32 pad; };
struct gem_mmap_offset { u32 handle; u32 pad; u64 offset; u64 flags; u64 extensions; };
struct id_pair { u32 id; u32 pad; };
struct vm_control { u64 extensions; u32 flags; u32 vm_id; };
struct prime_handle { u32 handle; u32 flags; int fd; };
struct exec_object { u32 handle; u32 relocation_count; u64 relocs, alignment, offset, flags, rsvd1, rsvd2; };
struct execbuffer {
	u64 buffers;
	u32 count, start, len, dr1, dr4, cliprect_count;
	u64 cliprects, flags, context, rsvd2;
};

/* What one lifetime does on top of open and close; a crash is a lifetime that destroys nothing itself. */
#define USE_CONTEXT 1U
#define USE_BUFFER 2U
#define USE_DRAW 4U
#define USE_CRASH 8U

struct client {
	u64 node;
	u32 context, vm, syncobj, handle;
	struct osum_drm_map map;
	int mapped;
};

static void (*print)(const char *text);
static int draws_accepted;

static void print_number(u64 value)
{
	char text[24];
	int at = sizeof(text) - 1;

	text[at] = 0;
	do {
		text[--at] = (char)('0' + value % 10);
		value /= 10;
	} while (value);
	print(text + at);
}

static s64 ioctl_on(u64 file, u32 request, void *arg)
{
	return fake_files_call(OSUM_DRMF_IOCTL, file, request, (u64)arg, 0);
}

static void make_context(struct client *c)
{
	struct id_pair context = { 0 };
	struct id_pair syncobj = { 0 };
	struct vm_control vm = { 0 };

	if (!ioctl_on(c->node, IOCTL_GEM_CONTEXT_CREATE, &context))
		c->context = context.id;
	if (!ioctl_on(c->node, IOCTL_GEM_VM_CREATE, &vm))
		c->vm = vm.vm_id;
	if (!ioctl_on(c->node, IOCTL_SYNCOBJ_CREATE, &syncobj))
		c->syncobj = syncobj.id;
}

static void make_buffer(struct client *c)
{
	struct gem_create create = { .size = 16 * PAGE };
	struct gem_mmap_offset at = { .flags = MMAP_OFFSET_WB };
	struct prime_handle prime = { .flags = PRIME_RDWR_CLOEXEC, .fd = -1 };

	if (ioctl_on(c->node, IOCTL_GEM_CREATE, &create))
		return;
	c->handle = create.handle;
	at.handle = prime.handle = create.handle;
	if (!ioctl_on(c->node, IOCTL_GEM_MMAP_OFFSET, &at))
		c->mapped = !fake_files_call(OSUM_DRMF_MMAP, c->node, at.offset, 16 * PAGE, (u64)&c->map);
	if (c->mapped)
		*(volatile u32 *)((const u64 *)c->map.value)[0] = BATCH_END;
	if (!ioctl_on(c->node, IOCTL_PRIME_HANDLE_TO_FD, &prime))
		fake_files_close(prime.fd);
}

static void draw(struct client *c)
{
	struct exec_object object = { .handle = c->handle };
	struct execbuffer exec = { .buffers = (u64)&object, .count = 1, .context = c->context };

	if (!ioctl_on(c->node, IOCTL_GEM_EXECBUFFER2, &exec))
		draws_accepted++;
}

static void destroy_objects(struct client *c)
{
	struct id_pair context = { .id = c->context };
	struct id_pair syncobj = { .id = c->syncobj };
	struct vm_control vm = { .vm_id = c->vm };
	struct id_pair buffer = { .id = c->handle };

	if (c->context)
		(void)ioctl_on(c->node, IOCTL_GEM_CONTEXT_DESTROY, &context);
	if (c->vm)
		(void)ioctl_on(c->node, IOCTL_GEM_VM_DESTROY, &vm);
	if (c->syncobj)
		(void)ioctl_on(c->node, IOCTL_SYNCOBJ_DESTROY, &syncobj);
	if (c->handle)
		(void)ioctl_on(c->node, IOCTL_GEM_CLOSE, &buffer);
}

static void nap(long ns)
{
	struct { long s, n; } t = { 0, ns };
	long rc;

	__asm__ volatile("syscall" : "=a"(rc) : "a"(35L), "D"(&t), "S"(0L) : "rcx", "r11", "memory");
}

/* The kernel calls a driver that is idle: deferred frees run there, as between two real clients. */
static void tick(void)
{
	(void)fake_files_call(OSUM_DRMF_TICK, 0, 0, 0, 0);
}

static unsigned long heap_used(void)
{
	return (unsigned long)fake_files_call(OSUM_DRMF_HEAP, 0, 0, 0, 0);
}

static int lifetime(u32 use)
{
	struct client c = { .node = (u64)fake_files_call(OSUM_DRMF_OPEN, 0, 1, 0, 0) };

	if ((s64)c.node <= 0)
		return 0;
	if (use & USE_CONTEXT)
		make_context(&c);
	if (use & USE_BUFFER)
		make_buffer(&c);
	if (use & USE_DRAW)
		draw(&c);
	if (!(use & USE_CRASH))
		destroy_objects(&c);
	if (c.mapped)
		(void)fake_files_call(OSUM_DRMF_UNMAP, c.map.cookie, 0, 0, 0);
	(void)fake_files_call(OSUM_DRMF_RELEASE, c.node, 0, 0, 0);
	nap(NAP_NS);
	tick();
	return 1;
}

/* Lowest heap seen between the lifetimes of one window; counts the lifetimes that opened and, with draws, drew. */
static unsigned long window_floor(u32 use, int *opened)
{
	unsigned long floor = ~0UL, used;
	int i;

	for (i = 0; i < WINDOW; i++) {
		*opened += lifetime(use);
		used = heap_used();
		if (used < floor)
			floor = used;
	}
	return floor;
}

static void scenario(const char *name, u32 use)
{
	unsigned long first, last = 0;
	int i, opened = 0, ok;

	for (i = 0; i < WARMUP; i++)
		(void)lifetime(use);
	draws_accepted = 0;
	first = window_floor(use, &opened);
	for (i = WINDOW; i < LIFETIMES; i += WINDOW)
		last = window_floor(use, &opened);
	ok = opened == LIFETIMES && (!(use & USE_DRAW) || draws_accepted == LIFETIMES) && last <= first;
	print("harness: leak ");
	print(name);
	print(ok ? " ok" : " FAIL");
	print(" opened=");
	print_number((u64)opened);
	print(" draws=");
	print_number((u64)draws_accepted);
	print(" floor_first=");
	print_number(first);
	print(" floor_last=");
	print_number(last);
	print("\n");
}

void gem_leak_report(void (*out)(const char *text))
{
	print = out;
	if (!fake_files_served())
		return;
	scenario("open", 0);
	scenario("context", USE_CONTEXT);
	scenario("buffer", USE_BUFFER);
	scenario("draw", USE_CONTEXT | USE_BUFFER | USE_DRAW);
	scenario("crash", USE_CONTEXT | USE_BUFFER | USE_DRAW | USE_CRASH);
}
