#include "lkpi.h"
#include "rt_check.h"

#define SYS_WRITE 1
#define SYS_EXIT 60
#define PAGE_BYTES 4096ULL
#define POOL_FRAMES 16384ULL
#define KERNEL_RUN_SLOTS 256
#define KERNEL_RUN_FRAMES_MAX 1024ULL
#define RX_PAGES 3000
#define CMD_RING_BYTES 8192
#define COHERENT_BYTES (1024 * 1024)
#define FW_COPY_BYTES (1536 * 1024)
#define FW_COPIES 3
#define SMALL_BYTES 200
#define HEAD_ROOM_FRAMES 1100ULL
#define PATTERN 0xAA
#define FRAGMENTED_RUN_FRAMES 64ULL
#define FRAGMENTED_PAGES 2000

struct run {
	u64 addr;
	u64 frames;
};

static u8 frame_pool[POOL_FRAMES * PAGE_BYTES] __attribute__((aligned(4096)));
static struct run runs[KERNEL_RUN_SLOTS];
static u64 pool_next;
/* Longest run the kernel still has; lowered to play fragmented memory. */
static u64 longest_run = KERNEL_RUN_FRAMES_MAX;
static u64 frames_open;
static u32 checks, failures, double_free_reports, exhausted_reports;
static void *rx[RX_PAGES];
static void *small[RX_PAGES];

static long sys3(long nr, long a, long b, long c)
{
	long ret;

	__asm__ volatile("syscall" : "=a"(ret) : "0"(nr), "D"(a), "S"(b), "d"(c) : "rcx", "r11", "memory");
	return ret;
}

static void out(const char *s)
{
	u32 n = 0;

	while (s[n])
		n++;
	sys3(SYS_WRITE, 1, (long)s, n);
}

static void out_num(const char *label, u64 v)
{
	char buf[32];
	int i = 31;

	buf[i] = 0;
	if (!v)
		buf[--i] = '0';
	for (; v; v /= 10)
		buf[--i] = '0' + v % 10;
	out(label);
	out(buf + i);
	out("\n");
}

void check(bool ok, const char *what)
{
	checks++;
	if (ok)
		return;
	failures++;
	out("FAIL ");
	out(what);
	out("\n");
}

static bool contains(const char *text, const char *word)
{
	u32 i, j;

	for (i = 0; text[i]; i++) {
		for (j = 0; word[j] && text[i + j] == word[j]; j++)
			;
		if (!word[j])
			return true;
	}
	return false;
}

int _printk(const char *fmt, ...)
{
	if (contains(fmt, "double free"))
		double_free_reports++;
	if (contains(fmt, "exhausted"))
		exhausted_reports++;
	return 0;
}

u64 k_frames(u64 count)
{
	u32 slot;

	if (count == 0 || count > longest_run || pool_next + count > POOL_FRAMES)
		return 0;
	for (slot = 0; slot < KERNEL_RUN_SLOTS && runs[slot].frames; slot++)
		;
	if (slot == KERNEL_RUN_SLOTS)
		return 0;
	runs[slot].addr = (u64)frame_pool + pool_next * PAGE_BYTES;
	runs[slot].frames = count;
	pool_next += count;
	frames_open += count;
	memset((void *)runs[slot].addr, 0xFF, count * PAGE_BYTES);
	return runs[slot].addr;
}

void k_frames_free(u64 addr, u64 count)
{
	u32 slot;

	for (slot = 0; slot < KERNEL_RUN_SLOTS; slot++) {
		if (runs[slot].frames != count || runs[slot].addr != addr)
			continue;
		runs[slot].frames = 0;
		frames_open -= count;
		if (frames_open == 0)
			pool_next = 0;
		return;
	}
	check(false, "kernel frees only runs it granted");
}

static bool all_zero(const u8 *p, u64 len)
{
	u64 i;

	for (i = 0; i < len; i++)
		if (p[i])
			return false;
	return true;
}

/* The first arena stays for good, and with it the heap blocks that describe it. */
static size_t idle_bytes;

static void settle(void)
{
	kfree(lkpi_alloc_aligned(PAGE_BYTES, PAGE_BYTES));
	idle_bytes = lkpi_heap_used();
	check(idle_bytes < 2 * PAGE_BYTES, "an idle heap holds the description of one arena");
}

static void rx_ring_footprint(void)
{
	u32 i;
	bool aligned = true, filled = true, zeroed = true;

	for (i = 0; i < RX_PAGES; i++) {
		rx[i] = lkpi_alloc_aligned(PAGE_BYTES, PAGE_BYTES);
		small[i] = kzalloc(SMALL_BYTES, 0);
		if (!rx[i] || !small[i]) {
			filled = false;
			break;
		}
		aligned = aligned && !((u64)rx[i] & (PAGE_BYTES - 1));
		zeroed = zeroed && all_zero(rx[i], PAGE_BYTES);
		memset(rx[i], PATTERN, PAGE_BYTES);
	}
	check(filled, "rx ring of 3000 pages with small allocations in between is served");
	check(aligned && zeroed, "pages are page aligned and zeroed");
	check(frames_open <= RX_PAGES + HEAD_ROOM_FRAMES, "pages cost no more than their size plus bounded slack");
	check(lkpi_heap_used() >= RX_PAGES * PAGE_BYTES, "heap accounting includes page runs");
	for (i = 0; i < RX_PAGES; i++) {
		kfree(rx[i]);
		kfree(small[i]);
	}
	check(lkpi_heap_used() == idle_bytes, "every page and small block returns to the heap");
}

static void ax201_mix(void)
{
	void *cmd[8], *coherent[4], *fw[FW_COPIES];
	u32 i;
	bool ok = true;

	for (i = 0; i < 8; i++)
		ok = ok && (cmd[i] = lkpi_alloc_aligned(CMD_RING_BYTES, PAGE_BYTES));
	for (i = 0; i < 4; i++)
		ok = ok && (coherent[i] = lkpi_alloc_aligned(COHERENT_BYTES, PAGE_BYTES));
	for (i = 0; i < FW_COPIES; i++)
		ok = ok && (fw[i] = kmalloc(FW_COPY_BYTES, 0));
	check(ok, "command rings, coherent firmware sections and firmware copies are served");
	for (i = 0; i < 8; i++)
		kfree(cmd[i]);
	for (i = 0; i < 4; i++)
		kfree(coherent[i]);
	for (i = 0; i < FW_COPIES; i++)
		kfree(fw[i]);
	check(lkpi_heap_used() == idle_bytes, "mixed allocations all return");
}

static void reuse_and_double_free(void)
{
	u8 *page = lkpi_alloc_aligned(PAGE_BYTES, PAGE_BYTES);
	u8 *again;

	memset(page, PATTERN, PAGE_BYTES);
	kfree(page);
	again = lkpi_alloc_aligned(PAGE_BYTES, PAGE_BYTES);
	check(again && all_zero(again, PAGE_BYTES), "a reused page is zeroed again");
	kfree(again);
	kfree(again);
	check(double_free_reports == 1, "a second free of the same page is reported once");
}

#define LARGEST_ORDER 9

/* alloc_pages(order): the block lies at a multiple of its size, also next to single pages. */
static void blocks_naturally_aligned(void)
{
	void *block[LARGEST_ORDER + 1];
	void *single[LARGEST_ORDER + 1];
	bool aligned = true;
	u32 order;

	for (order = 0; order <= LARGEST_ORDER; order++) {
		size_t bytes = PAGE_BYTES << order;

		single[order] = lkpi_alloc_aligned(PAGE_BYTES, PAGE_BYTES);
		block[order] = lkpi_alloc_aligned(bytes, bytes);
		aligned = aligned && block[order] && !((u64)block[order] & (bytes - 1)) && all_zero(block[order], bytes);
	}
	check(aligned, "a block of 2^n pages lies at a multiple of its size");
	for (order = 0; order <= LARGEST_ORDER; order++) {
		kfree(single[order]);
		kfree(block[order]);
	}
}

static void fragmented_memory_is_served(void)
{
	u32 before = exhausted_reports;
	u32 got = 0;
	u32 i;

	longest_run = FRAGMENTED_RUN_FRAMES;
	while (got < FRAGMENTED_PAGES && (rx[got] = lkpi_alloc_aligned(PAGE_BYTES, PAGE_BYTES)))
		got++;
	check(got == FRAGMENTED_PAGES && exhausted_reports == before,
	      "single pages are served while the kernel only has short runs left");
	for (i = 0; i < got; i++)
		kfree(rx[i]);
	longest_run = KERNEL_RUN_FRAMES_MAX;
}

static void exhaustion_unwinds(void)
{
	u32 got = 0;
	u32 i;

	while (got < RX_PAGES && (rx[got] = lkpi_alloc_aligned(PAGE_BYTES, PAGE_BYTES)))
		got++;
	for (i = 0; i < got; i++)
		kfree(rx[i]);
	check(lkpi_alloc_aligned(PAGE_BYTES, PAGE_BYTES) != NULL, "allocation works again after the pool was pushed to its limit");
	lkpi_heap_release();
	check(frames_open == 0, "release hands every run back to the kernel");
}

static void oversized_refused(void)
{
	check(lkpi_alloc_aligned((KERNEL_RUN_FRAMES_MAX + 1) * PAGE_BYTES, PAGE_BYTES) == NULL, "a request above the kernel run limit is refused");
	check(lkpi_alloc_aligned(64, 64) == NULL, "an unsupported alignment is refused");
}

#define MIXED 4000
#define ROUNDS 60000
#define PAIRS 2000

static u8 *mixed[MIXED];
static u32 mixed_bytes[MIXED];
static u32 seed = 1;

static u32 next_random(void)
{
	seed = seed * 1664525u + 1013904223u;
	return seed >> 8;
}

/* Mostly the small objects of a driver, now and then something large. */
static u32 random_size(void)
{
	u32 r = next_random();

	return r % 50 ? 1 + r % 700 : 1 + r % 90000;
}

static bool holds(const u8 *p, u32 bytes, u8 value)
{
	return p[0] == value && p[bytes / 2] == value && p[bytes - 1] == value;
}

/* Every object keeps what was written into it, whatever comes and goes beside it, and in the end the heap is in one piece. */
static void objects_come_and_go(void)
{
	size_t before = lkpi_heap_used();
	bool kept = true;
	u32 i, k;

	for (i = 0; i < ROUNDS; i++) {
		k = next_random() % MIXED;
		if (mixed[k]) {
			kept = kept && holds(mixed[k], mixed_bytes[k], (u8)k);
			kfree(mixed[k]);
			mixed[k] = NULL;
			continue;
		}
		mixed_bytes[k] = random_size();
		mixed[k] = kmalloc(mixed_bytes[k], 0);
		kept = kept && mixed[k] && ksize(mixed[k]) >= mixed_bytes[k];
		if (mixed[k])
			memset(mixed[k], (u8)k, mixed_bytes[k]);
	}
	for (k = 0; k < MIXED; k++) {
		kept = kept && (!mixed[k] || holds(mixed[k], mixed_bytes[k], (u8)k));
		kfree(mixed[k]);
		mixed[k] = NULL;
	}
	check(kept, "objects of all sizes keep their content while others come and go");
	check(lkpi_heap_used() == before, "all of them are given back");
}

static void neighbours_grow_together(void)
{
	u32 frames = 0;
	void *part[4], *whole;
	u32 i;

	lkpi_heap_release();
	for (i = 0; i < 4; i++)
		part[i] = kmalloc(60000, 0);
	frames = frames_open;
	kfree(part[0]);
	kfree(part[2]);
	kfree(part[1]);
	whole = kmalloc(180000, 0);
	check(whole && frames_open == frames, "three free blocks side by side serve a request of their total size");
	kfree(whole);
	kfree(whole);
	check(double_free_reports == 2, "a second free of an object is reported once");
	kfree(part[3]);
}

static u64 cycles(void)
{
	u32 low, high;

	__asm__ volatile("lfence; rdtsc" : "=a"(low), "=d"(high));
	return (u64)high << 32 | low;
}

/* The best of a few rounds: the machine does other things, too. */
static u64 cost_of_pairs(void)
{
	u64 best = ~0ULL;
	u32 round, i;

	for (round = 0; round < 20; round++) {
		u64 from = cycles();

		for (i = 0; i < PAIRS; i++)
			kfree(kmalloc(64 + i % 256, 0));
		from = cycles() - from;
		best = from < best ? from : best;
	}
	return best;
}

/* A GPU driver keeps ten thousand objects and makes dozens per job. */
static void cost_does_not_grow(void)
{
	u64 alone, crowded;
	u32 i;

	lkpi_heap_release();
	alone = cost_of_pairs();
	for (i = 0; i < MIXED; i++)
		mixed[i] = kmalloc(200, 0);
	for (i = 0; i < MIXED; i += 2) {
		kfree(mixed[i]);
		mixed[i] = NULL;
	}
	crowded = cost_of_pairs();
	check(crowded < alone * 8, "an object costs the same beside thousands of others");
	for (i = 0; i < MIXED; i++) {
		kfree(mixed[i]);
		mixed[i] = NULL;
	}
}

int main_entry(void)
{
	settle();
	rx_ring_footprint();
	ax201_mix();
	reuse_and_double_free();
	neighbours_grow_together();
	objects_come_and_go();
	cost_does_not_grow();
	object_caches();
	blocks_naturally_aligned();
	oversized_refused();
	fragmented_memory_is_served();
	exhaustion_unwinds();
	out_num("checks=", checks);
	out_num("failures=", failures);
	return failures ? 1 : 0;
}

void _start(void)
{
	sys3(SYS_EXIT, main_entry(), 0, 0);
	for (;;)
		;
}
