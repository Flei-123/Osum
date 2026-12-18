// SPDX-License-Identifier: GPL-2.0-only
// Host check of shim header inlines that real DRM code relies on (list splicing, atomic64, mm/vma helpers).
// Freestanding like harness.c: no libc, the result is the exit code (0 = every check held) plus one line on stdout.
#include <linux/kernel.h>
#include <linux/list.h>
#include <linux/atomic.h>
#include <linux/mm.h>
#include <linux/mutex.h>
#include <linux/semaphore.h>
#include <linux/bitops.h>
#include <linux/jiffies.h>
#include <linux/kref.h>
#include <linux/refcount.h>
#include <linux/spinlock.h>
#include <linux/string.h>
#include <linux/ioport.h>

struct item {
	int id;
	struct list_head node;
};

static struct item items[6];

static long sys_call3(long nr, long a, long b, long c)
{
	long ret;
	__asm__ volatile("syscall" : "=a"(ret) : "a"(nr), "D"(a), "S"(b), "d"(c) : "rcx", "r11", "memory");
	return ret;
}

// Writes the ids of @head in order as digits ("012") into @out; returns the count.
static int ids_of(struct list_head *head, char *out)
{
	struct item *it;
	int n = 0;

	list_for_each_entry(it, head, node)
		out[n++] = (char)('0' + it->id);
	out[n] = 0;
	return n;
}

static int same(const char *a, const char *b)
{
	while (*a && *a == *b) {
		a++;
		b++;
	}
	return *a == *b;
}

static void fill(struct list_head *head, int first, int count)
{
	INIT_LIST_HEAD(head);
	for (int i = first; i < first + count; i++) {
		items[i].id = i;
		list_add_tail(&items[i].node, head);
	}
}

static int check_lists(void)
{
	struct list_head a, b;
	char buf[8];
	int fails = 0;

	fill(&a, 0, 3);
	fill(&b, 3, 3);
	list_splice_init(&b, &a);
	ids_of(&a, buf);
	fails += !same(buf, "345012");
	fails += !list_empty(&b);
	fill(&a, 0, 4);
	list_rotate_to_front(&items[2].node, &a);
	ids_of(&a, buf);
	fails += !same(buf, "2301");
	return fails;
}

static int check_atomics(void)
{
	atomic64_t v = ATOMIC64_INIT(10);
	int fails = 0;

	atomic64_add(5, &v);
	atomic64_sub(3, &v);
	fails += atomic64_read(&v) != 12;
	fails += atomic64_xchg(&v, 40) != 12;
	fails += atomic64_read(&v) != 40;
	return fails;
}

static int check_mm(void)
{
	struct vm_area_struct vma = { .vm_start = 0x10000, .vm_end = 0x10000 + 3 * PAGE_SIZE, .vm_flags = VM_READ };
	int fails = 0;

	fails += vma_pages(&vma) != 3;
	vm_flags_set(&vma, VM_MAYWRITE);
	fails += !is_cow_mapping(vma.vm_flags);
	vm_flags_set(&vma, VM_SHARED);
	fails += is_cow_mapping(vma.vm_flags);
	vm_flags_clear(&vma, VM_SHARED | VM_MAYWRITE);
	fails += vma.vm_flags != VM_READ;
	fails += min_not_zero(0u, 7u) != 7 || min_not_zero(9u, 0u) != 9 || min_not_zero(4u, 6u) != 4;
	fails += nsecs_to_jiffies(NSEC_PER_SEC) != HZ;
	fails += !fault_flag_allow_retry_first(FAULT_FLAG_ALLOW_RETRY);
	fails += fault_flag_allow_retry_first(FAULT_FLAG_ALLOW_RETRY | FAULT_FLAG_TRIED);
	fails += untagged_addr(0x1234UL) != 0x1234UL;
	fails += pfn_valid(0) || !pfn_valid(1) || page_is_ram(0) || !page_is_ram(1);
	fails += is_vmalloc_addr(&vma);
	return fails;
}

static int check_locks_and_bits(void)
{
	struct rw_semaphore rw;
	struct semaphore sem;
	unsigned long a[2] = { 0, 0 }, b[2] = { 0, 0 }, dst[2] = { 0, 0 };
	int fails = 0;

	init_rwsem(&rw);
	fails += down_read_trylock(&rw) != 1 || rw.count != 1;
	up_read(&rw);
	down_write(&rw);
	fails += down_read_trylock(&rw) != 0 || rw.count != -1;
	up_write(&rw);
	sema_init(&sem, 1);
	fails += down_trylock(&sem) != 0 || sem.count != 0;
	fails += down_trylock(&sem) != 1;
	up(&sem);
	fails += sem.count != 1;
	down(&sem);
	fails += sem.count != 0;
	bitmap_set(a, 62, 4);
	fails += a[0] != (3UL << 62) || a[1] != 3UL;
	bitmap_set(b, 1, 2);
	bitmap_or(dst, a, b, 128);
	fails += dst[0] != ((3UL << 62) | 6UL) || dst[1] != 3UL;
	return fails;
}

// The string helpers below call the runtime (drmrt/strlib.c in the modules); the host check brings the few it needs.
#define NO_PATTERNS __attribute__((optimize("no-tree-loop-distribute-patterns")))
NO_PATTERNS size_t strnlen(const char *s, size_t max)
{
	size_t n = 0;

	while (n < max && s[n])
		n++;
	return n;
}
NO_PATTERNS size_t strlen(const char *s)
{
	return strnlen(s, (size_t)-1);
}
NO_PATTERNS int strncmp(const char *a, const char *b, size_t n)
{
	size_t i;

	for (i = 0; i < n; i++) {
		if (a[i] != b[i])
			return (unsigned char)a[i] - (unsigned char)b[i];
		if (!a[i])
			break;
	}
	return 0;
}
NO_PATTERNS void *memcpy(void *dst, const void *src, size_t n)
{
	size_t i;

	for (i = 0; i < n; i++)
		((char *)dst)[i] = ((const char *)src)[i];
	return dst;
}
NO_PATTERNS void *memset(void *dst, int c, size_t n)
{
	size_t i;

	for (i = 0; i < n; i++)
		((char *)dst)[i] = (char)c;
	return dst;
}
NO_PATTERNS void *memchr_inv(const void *start, int c, size_t bytes)
{
	size_t i;

	for (i = 0; i < bytes; i++)
		if (((const unsigned char *)start)[i] != (unsigned char)c)
			return (void *)((const char *)start + i);
	return NULL;
}
NO_PATTERNS void *memset64(u64 *dst, u64 value, size_t count)
{
	size_t i;

	for (i = 0; i < count; i++)
		dst[i] = value;
	return dst;
}

static int memcmp_bytes(const char *a, const char *b, size_t n)
{
	size_t i;

	for (i = 0; i < n; i++)
		if (a[i] != b[i])
			return 1;
	return 0;
}

static int released;

static void note_release(struct kref *kref)
{
	(void)kref;
	released++;
}

static int check_resources_and_clamps(void)
{
	struct resource outer = DEFINE_RES_MEM(0x1000, 0x1000), inner = DEFINE_RES_MEM(0x1400, 0x100);
	struct resource io = DEFINE_RES_IO(0x1400, 0x100), unset = DEFINE_RES_MEM(0x1400, 0x100);
	int values[3] = { 5, 3, 9 };
	unsigned char byte = 200;
	int fails = 0;

	unset.flags |= IORESOURCE_UNSET;
	fails += resource_size(&outer) != 0x1000;
	fails += !resource_contains(&outer, &inner) || resource_contains(&inner, &outer);
	fails += resource_contains(&outer, &io) || resource_contains(&outer, &unset);
	fails += clamp_val(7, 1, 3) != 3 || clamp_val(-4, 1, 3) != 1 || clamp_val(2, 1, 3) != 2;
	fails += clamp_val(byte, 10, 100) != 100;
	fails += min_array(values, 3) != 3;
	fails += in_interrupt() != 0 || !in_task();
	return fails;
}

static int check_string_helpers(void)
{
	char name[6];
	char zeros[4] = { 0 };
	char dirty[4] = { 0, 0, 1, 0 };
	void *slots[2];
	int fails = 0;

	strtomem_pad(name, "abc", 'x');
	fails += memcmp_bytes(name, "abcxxx", 6);
	strtomem_pad(name, "longer-than-six", 0);
	fails += memcmp_bytes(name, "longer", 6);
	fails += !mem_is_zero(zeros, sizeof(zeros)) || mem_is_zero(dirty, sizeof(dirty));
	memset_p(slots, slots, 2);
	fails += slots[0] != (void *)slots || slots[1] != (void *)slots;
	fails += str_has_prefix("drm_dev", "drm_") != 4 || str_has_prefix("dr", "drm_") != 0;
	return fails;
}

static int check_dec_and_lock(void)
{
	refcount_t ref = REFCOUNT_INIT(2);
	struct kref kref = KREF_INIT(2);
	atomic_t count = ATOMIC_INIT(2);
	spinlock_t lock;
	unsigned long flags;
	int fails = 0;

	spin_lock_init(&lock);
	fails += refcount_dec_and_lock(&ref, &lock) || lock.locked || refcount_read(&ref) != 1;
	fails += !refcount_dec_and_lock(&ref, &lock) || !lock.locked || refcount_read(&ref) != 0;
	spin_unlock(&lock);
	refcount_set(&ref, 2);
	fails += refcount_dec_and_lock_irqsave(&ref, &lock, &flags) || lock.locked;
	fails += !refcount_dec_and_lock_irqsave(&ref, &lock, &flags) || !lock.locked;
	spin_unlock_irqrestore(&lock, flags);
	fails += kref_put_lock(&kref, note_release, &lock) || released != 0 || lock.locked;
	fails += !kref_put_lock(&kref, note_release, &lock) || released != 1 || !lock.locked;
	spin_unlock(&lock);
	fails += atomic_dec_and_lock_irqsave(&count, &lock, flags) || lock.locked;
	fails += !atomic_dec_and_lock_irqsave(&count, &lock, flags) || !lock.locked || atomic_read(&count) != 0;
	return fails;
}

void _start(void)
{
	int fails = check_lists() + check_atomics() + check_mm() + check_locks_and_bits() +
		check_resources_and_clamps() + check_string_helpers() + check_dec_and_lock();
	static const char ok_line[] = "inlines: ok\n";
	static const char bad_line[] = "inlines: FAIL\n";

	if (fails)
		sys_call3(1, 1, (long)bad_line, sizeof(bad_line) - 1);
	else
		sys_call3(1, 1, (long)ok_line, sizeof(ok_line) - 1);
	sys_call3(60, fails ? 1 : 0, 0, 0);
	__builtin_unreachable();
}
