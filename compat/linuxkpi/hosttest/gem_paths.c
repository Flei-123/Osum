// SPDX-License-Identifier: GPL-2.0-only
// Mesa's buffer path on the unmodified i915, no GPU needed: create, map, share as a dma-buf, map that, wait for it. The heap is
// fragmented first, so the pages of the big buffer are not in a row, which is the normal case on a machine that has been running.
// Physical addresses are plain pointers on the host, so the checks write through the page list the kernel would map.
#include <osum/osum_if.h>
#include "fake_files.h"
#include "gem_paths.h"

typedef unsigned int u32;
typedef unsigned long long u64;
typedef long long s64;

#define PAGE 4096U
#define SMALL_BUFFERS 16
#define BIG_PAGES 64U
#define WORDS_PER_PAGE (PAGE / sizeof(u32))

/* include/uapi/drm/i915_drm.h, drm.h and linux/dma-buf.h */
#define IOCTL_GEM_CREATE 0xC010645BU
#define IOCTL_GEM_PREAD 0x4020645CU
#define IOCTL_GEM_MMAP_OFFSET 0xC0206464U
#define IOCTL_GEM_CLOSE 0x40086409U
#define IOCTL_PRIME_HANDLE_TO_FD 0xC00C642DU
#define IOCTL_DMA_BUF_SYNC 0x40086200U
#define IOCTL_DMA_BUF_EXPORT_SYNC_FILE 0xC0086202U
#define IOCTL_DMA_BUF_IMPORT_SYNC_FILE 0x40086203U
#define MMAP_OFFSET_WC 1ULL
#define MMAP_OFFSET_WB 2ULL
#define SYNC_READ 1ULL
#define SYNC_WRITE 2ULL
#define SYNC_END 4ULL
#define PRIME_RDWR_CLOEXEC 0x80002U
#define SEEK_END 2ULL
#define POLL_IN_OUT 5
#define LOAD_DEVICE 0x5916ULL

struct gem_create { u64 size; u32 handle; u32 pad; };
struct gem_pread { u32 handle; u32 pad; u64 offset; u64 size; u64 data; };
struct gem_mmap_offset { u32 handle; u32 pad; u64 offset; u64 flags; u64 extensions; };
struct gem_close { u32 handle; u32 pad; };
struct prime_handle { u32 handle; u32 flags; int fd; };
struct sync_file_arg { u32 flags; int fd; };

struct mapping {
	struct osum_drm_map map;
	const u64 *pages;
};

static void (*print)(const char *text);
static u64 node;
static u32 readback[BIG_PAGES * WORDS_PER_PAGE];

static void check(const char *name, int good)
{
	print("harness: gem ");
	print(name);
	print(good ? " ok\n" : " FAIL\n");
}

static s64 ioctl_on(u64 file, u32 request, void *arg)
{
	return fake_files_call(OSUM_DRMF_IOCTL, file, request, (u64)arg, 0);
}

static u32 buffer_create(u64 bytes)
{
	struct gem_create create = { .size = bytes };

	return ioctl_on(node, IOCTL_GEM_CREATE, &create) ? 0 : create.handle;
}

static void buffer_close(u32 handle)
{
	struct gem_close close = { .handle = handle };

	(void)ioctl_on(node, IOCTL_GEM_CLOSE, &close);
}

static s64 map_file(u64 file, u64 offset, u64 bytes, struct mapping *mapping)
{
	s64 rc = fake_files_call(OSUM_DRMF_MMAP, file, offset, bytes, (u64)&mapping->map);

	mapping->pages = rc ? 0 : (const u64 *)mapping->map.value;
	return rc;
}

static s64 map_buffer(u32 handle, u64 type, u64 bytes, struct mapping *mapping)
{
	struct gem_mmap_offset at = { .handle = handle, .flags = type };
	s64 rc = ioctl_on(node, IOCTL_GEM_MMAP_OFFSET, &at);

	return rc ? rc : map_file(node, at.offset, bytes, mapping);
}

static void unmap(struct mapping *mapping)
{
	if (mapping->pages)
		(void)fake_files_call(OSUM_DRMF_UNMAP, mapping->map.cookie, 0, 0, 0);
	mapping->pages = 0;
}

/* Fills small buffers with pages, then frees every second one: the next big buffer gets the holes. */
static void fragment(u32 *kept)
{
	u32 handles[SMALL_BUFFERS];
	int i;

	for (i = 0; i < SMALL_BUFFERS; i++) {
		struct mapping small = { 0 };

		handles[i] = buffer_create(PAGE);
		(void)map_buffer(handles[i], MMAP_OFFSET_WB, PAGE, &small);
		unmap(&small);
	}
	for (i = 0; i < SMALL_BUFFERS; i++) {
		if (i & 1)
			buffer_close(handles[i]);
		else
			kept[i / 2] = handles[i];
	}
}

static int is_scattered(const struct mapping *mapping)
{
	u32 i;

	for (i = 1; i < mapping->map.pages; i++) {
		if (mapping->pages[i] != mapping->pages[i - 1] + PAGE)
			return 1;
	}
	return 0;
}

static int reads_back(u32 handle)
{
	struct gem_pread pread = { .handle = handle, .size = sizeof(readback), .data = (u64)readback };
	u32 i;

	if (ioctl_on(node, IOCTL_GEM_PREAD, &pread))
		return 0;
	for (i = 0; i < BIG_PAGES; i++) {
		if (readback[i * WORDS_PER_PAGE] != i + 1)
			return 0;
	}
	return 1;
}

static void check_mapping(u32 handle)
{
	struct mapping cached = { 0 };
	struct mapping combined = { 0 };
	int mapped = !map_buffer(handle, MMAP_OFFSET_WB, BIG_PAGES * PAGE, &cached) && cached.map.pages == BIG_PAGES;
	u32 i;

	check("map", mapped);
	if (!mapped)
		return;
	check("scattered", is_scattered(&cached));
	for (i = 0; i < BIG_PAGES; i++)
		*(volatile u32 *)cached.pages[i] = i + 1;
	check("content", reads_back(handle));
	check("cached", cached.map.attr == OSUM_IOREMAP_WB);
	check("write_combined", !map_buffer(handle, MMAP_OFFSET_WC, BIG_PAGES * PAGE, &combined)
	      && combined.map.attr == OSUM_IOREMAP_WC && combined.pages[1] == cached.pages[1]);
	unmap(&combined);
	unmap(&cached);
}

static void check_sync_files(u64 file)
{
	struct sync_file_arg arg = { .flags = SYNC_READ, .fd = -1 };
	int exported = !ioctl_on(file, IOCTL_DMA_BUF_EXPORT_SYNC_FILE, &arg) && fake_files_of(arg.fd);

	check("export_sync_file", exported && (fake_files_call(OSUM_DRMF_POLL, fake_files_of(arg.fd), 0, 0, 0) & 1));
	arg.flags = SYNC_WRITE;
	check("import_sync_file", exported && !ioctl_on(file, IOCTL_DMA_BUF_IMPORT_SYNC_FILE, &arg));
	fake_files_close(arg.fd);
	arg.flags = 0;
	check("sync_file_flags_refused", ioctl_on(file, IOCTL_DMA_BUF_EXPORT_SYNC_FILE, &arg) < 0);
}

static void check_dmabuf(u32 handle)
{
	struct prime_handle prime = { .handle = handle, .flags = PRIME_RDWR_CLOEXEC, .fd = -1 };
	struct mapping shared = { 0 };
	struct mapping beyond = { 0 };
	u64 begin = SYNC_READ;
	u64 end = SYNC_READ | SYNC_END;
	u64 nothing = 0;
	u64 file;

	(void)ioctl_on(node, IOCTL_PRIME_HANDLE_TO_FD, &prime);
	file = fake_files_of(prime.fd);
	check("export", file != 0);
	if (!file)
		return;
	check("dmabuf_size", fake_files_call(OSUM_DRMF_SEEK, file, 0, SEEK_END, 0) == BIG_PAGES * PAGE);
	check("dmabuf_ready", fake_files_call(OSUM_DRMF_POLL, file, 0, 0, 0) == POLL_IN_OUT);
	check("dmabuf_map", !map_file(file, 0, BIG_PAGES * PAGE, &shared)
	      && *(volatile u32 *)shared.pages[BIG_PAGES - 1] == BIG_PAGES);
	check("dmabuf_map_beyond_refused", map_file(file, PAGE, BIG_PAGES * PAGE, &beyond) < 0);
	check("dmabuf_sync", !ioctl_on(file, IOCTL_DMA_BUF_SYNC, &begin) && !ioctl_on(file, IOCTL_DMA_BUF_SYNC, &end));
	check("dmabuf_sync_without_direction_refused", ioctl_on(file, IOCTL_DMA_BUF_SYNC, &nothing) < 0);
	check_sync_files(file);
	/* The mapping keeps the pages after the last descriptor and handle. */
	fake_files_close(prime.fd);
	buffer_close(handle);
	check("dmabuf_map_outlives_buffer", shared.pages && *(volatile u32 *)shared.pages[1] == 2);
	unmap(&shared);
}

/* The fake engines never run a batch: the report must name the chip, move its clock and show no work. */
static void check_load(void)
{
	struct osum_gpu_load first = { 0 }, second = { 0 };
	s64 rc = fake_files_call(OSUM_DRMF_LOAD, 0, (u64)&first, 0, 0) | fake_files_call(OSUM_DRMF_LOAD, 0, (u64)&second, 0, 0);

	check("load_reported", !rc && first.device == LOAD_DEVICE);
	check("load_clock_moves", second.now_ns > first.now_ns);
	check("load_never_above_wall_time", second.busy_ns[0] - first.busy_ns[0] <= second.now_ns - first.now_ns);
}

void gem_paths_report(void (*out)(const char *text))
{
	u32 kept[SMALL_BUFFERS / 2];
	u32 big;
	int i;

	print = out;
	check("served", fake_files_served());
	if (!fake_files_served())
		return;
	node = (u64)fake_files_call(OSUM_DRMF_OPEN, 0, 1, 0, 0);
	check("open", (s64)node > 0);
	fragment(kept);
	big = buffer_create(BIG_PAGES * PAGE);
	check("create", big != 0);
	check_mapping(big);
	check_dmabuf(big);
	for (i = 0; i < SMALL_BUFFERS / 2; i++)
		buffer_close(kept[i]);
	check_load();
	(void)fake_files_call(OSUM_DRMF_RELEASE, node, 0, 0, 0);
	check("descriptors_closed", fake_files_open_count() == 0);
}
