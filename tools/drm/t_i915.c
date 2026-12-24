/* SPDX-License-Identifier: GPL-2.0-only
 * M5/M6 measurement through the i915 uAPI (docs/GPU-PLAN.md section 16): t_i915 [expected chipset id, e.g. 0x5916]
 *   M5  driver name, CHIPSET_ID, REVISION, I915_QUERY (engines, topology, memory regions)
 *   M6  MI_STORE_DWORD_IMM in a softpinned batch on the render engine, submitted from ring 3, 100 times
 * Exit 0: everything passed; 1: a check failed; 2: no i915 device. M6 stops at the first lost store or hang.
 * Tested on the host against t_i915_fake.c (tools/drm/i915probe.sh).
 */
#define TNAME "t_i915"
#include "../unterbau/t.h"
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include "drm.h"
#include "i915_drm.h"

#define NODES_PER_KIND 8
#define STORE_ROUNDS 100
#define WAIT_NS 2000000000ll
#define PAGE_BYTES 4096
#define BATCH_AT 0x100000ull
#define TARGET_AT 0x200000ull
#define MARKER 0x600D0000u
#define POISON 0xDEADBEEFu
/* Gen8+ command streamer encodings; the store is four dwords with a 48-bit address. */
#define MI_STORE_DWORD_IMM_GEN8 ((0x20u << 23) | 2)
#define MI_BATCH_END (0x0Au << 23)

#define EXPECT(name, cond, ...) \
    do { if (cond) PASS(name, __VA_ARGS__); else { FAIL(name, __VA_ARGS__); failures++; } } while (0)

struct bo { uint32_t handle; uint32_t *map; };

static int failures;

static int xioctl(int fd, unsigned long request, void *arg)
{
    int rc;
    do {
        rc = ioctl(fd, request, arg);
    } while (rc < 0 && (errno == EINTR || errno == EAGAIN));
    return rc;
}

static int driver_name(int fd, char *name, size_t cap)
{
    struct drm_version v = { .name = name, .name_len = cap - 1 };
    if (xioctl(fd, DRM_IOCTL_VERSION, &v) < 0)
        return -1;
    name[v.name_len < cap ? v.name_len : cap - 1] = 0;
    return 0;
}

static int open_if_i915(const char *path)
{
    char name[32];
    int fd = open(path, O_RDWR | O_CLOEXEC);
    if (fd >= 0 && driver_name(fd, name, sizeof name) == 0 && strcmp(name, "i915") == 0)
        return fd;
    if (fd >= 0)
        close(fd);
    return -1;
}

static int open_i915(char *path, size_t cap)
{
    for (int i = 0; i < 2 * NODES_PER_KIND; i++) {
        if (i < NODES_PER_KIND)
            snprintf(path, cap, "/dev/dri/renderD%d", 128 + i);
        else
            snprintf(path, cap, "/dev/dri/card%d", i - NODES_PER_KIND);
        int fd = open_if_i915(path);
        if (fd >= 0)
            return fd;
    }
    return -1;
}

static int param(int fd, int which, int *value)
{
    struct drm_i915_getparam gp = { .param = which, .value = value };
    return xioctl(fd, DRM_IOCTL_I915_GETPARAM, &gp);
}

/* Two passes like every i915 user: the first asks for the size. NULL when the query is refused. */
static void *query(int fd, uint64_t id, int *len)
{
    struct drm_i915_query_item item = { .query_id = id };
    struct drm_i915_query q = { .num_items = 1, .items_ptr = (uintptr_t)&item };
    if (xioctl(fd, DRM_IOCTL_I915_QUERY, &q) < 0 || item.length <= 0)
        return NULL;
    void *data = calloc(1, item.length);
    item.data_ptr = (uintptr_t)data;
    if (data == NULL || xioctl(fd, DRM_IOCTL_I915_QUERY, &q) < 0 || item.length <= 0) {
        free(data);
        return NULL;
    }
    *len = item.length;
    return data;
}

static void measure_identity(int fd, long expected)
{
    int chipset = 0, revision = -1;
    int got = param(fd, I915_PARAM_CHIPSET_ID, &chipset) == 0;
    EXPECT("chipset_id", got && (expected == 0 || chipset == expected), "0x%04x expected 0x%04lx", chipset, expected);
    EXPECT("revision", param(fd, I915_PARAM_REVISION, &revision) == 0, "0x%02x", revision);
}

static void measure_engines(int fd)
{
    int len = 0, render = 0;
    struct drm_i915_query_engine_info *info = query(fd, DRM_I915_QUERY_ENGINE_INFO, &len);
    for (uint32_t i = 0; info && i < info->num_engines; i++)
        render += info->engines[i].engine.engine_class == I915_ENGINE_CLASS_RENDER;
    EXPECT("engines", render > 0, "total=%u render=%d", info ? info->num_engines : 0, render);
    free(info);
}

static int count_bits(const uint8_t *bytes, int n)
{
    int total = 0;
    for (int i = 0; i < n; i++)
        total += __builtin_popcount(bytes[i]);
    return total;
}

static void measure_topology(int fd)
{
    int len = 0, eus = 0;
    struct drm_i915_query_topology_info *t = query(fd, DRM_I915_QUERY_TOPOLOGY_INFO, &len);
    if (t && (int)sizeof *t + t->eu_offset <= len)
        eus = count_bits(t->data + t->eu_offset, len - (int)sizeof *t - t->eu_offset);
    EXPECT("topology", eus > 0, "slices=%u subslices=%u eus=%d", t ? t->max_slices : 0, t ? t->max_subslices : 0, eus);
    free(t);
}

static void measure_memory(int fd)
{
    int len = 0;
    struct drm_i915_query_memory_regions *r = query(fd, DRM_I915_QUERY_MEMORY_REGIONS, &len);
    EXPECT("memory_regions", r && r->num_regions > 0, "regions=%u", r ? r->num_regions : 0);
    free(r);
}

static int bo_new(int fd, struct bo *bo, uint64_t mmap_type)
{
    struct drm_i915_gem_create create = { .size = PAGE_BYTES };
    if (xioctl(fd, DRM_IOCTL_I915_GEM_CREATE, &create) < 0)
        return -1;
    struct drm_i915_gem_mmap_offset at = { .handle = create.handle, .flags = mmap_type };
    if (xioctl(fd, DRM_IOCTL_I915_GEM_MMAP_OFFSET, &at) < 0)
        return -1;
    void *map = mmap(NULL, PAGE_BYTES, PROT_READ | PROT_WRITE, MAP_SHARED, fd, at.offset);
    if (map == MAP_FAILED)
        return -1;
    bo->handle = create.handle;
    bo->map = map;
    return 0;
}

/* The batch goes last (i915 default); both objects sit at fixed addresses, so no relocations. */
static int submit(int fd, const struct bo *batch, const struct bo *target)
{
    struct drm_i915_gem_exec_object2 obj[2] = {
        { .handle = target->handle, .offset = TARGET_AT,
          .flags = EXEC_OBJECT_PINNED | EXEC_OBJECT_SUPPORTS_48B_ADDRESS | EXEC_OBJECT_WRITE },
        { .handle = batch->handle, .offset = BATCH_AT,
          .flags = EXEC_OBJECT_PINNED | EXEC_OBJECT_SUPPORTS_48B_ADDRESS },
    };
    struct drm_i915_gem_execbuffer2 exec = {
        .buffers_ptr = (uintptr_t)obj, .buffer_count = 2, .batch_len = 6 * sizeof(uint32_t),
        .flags = I915_EXEC_RENDER,
    };
    return xioctl(fd, DRM_IOCTL_I915_GEM_EXECBUFFER2, &exec);
}

/* One store from the GPU; 0 when the marker arrived in time. */
static int store_once(int fd, const struct bo *batch, const struct bo *target, uint32_t value)
{
    target->map[0] = POISON;
    batch->map[0] = MI_STORE_DWORD_IMM_GEN8;
    batch->map[1] = (uint32_t)TARGET_AT;
    batch->map[2] = (uint32_t)(TARGET_AT >> 32);
    batch->map[3] = value;
    batch->map[4] = MI_BATCH_END;
    batch->map[5] = 0;
    if (submit(fd, batch, target) < 0)
        return -1;
    struct drm_i915_gem_wait wait = { .bo_handle = target->handle, .timeout_ns = WAIT_NS };
    if (xioctl(fd, DRM_IOCTL_I915_GEM_WAIT, &wait) < 0)
        return -1;
    __sync_synchronize();
    return target->map[0] == value ? 0 : -1;
}

static void measure_resets(int fd)
{
    struct drm_i915_reset_stats s = { 0 };
    int got = xioctl(fd, DRM_IOCTL_I915_GET_RESET_STATS, &s) == 0;
    EXPECT("resets", got && s.reset_count == 0 && s.batch_active == 0 && s.batch_pending == 0,
           "reset_count=%u active=%u pending=%u", s.reset_count, s.batch_active, s.batch_pending);
}

static void measure_store(int fd)
{
    int llc = 0, rounds = 0;
    param(fd, I915_PARAM_HAS_LLC, &llc);
    struct bo batch, target;
    uint64_t type = llc ? I915_MMAP_OFFSET_WB : I915_MMAP_OFFSET_WC;
    if (bo_new(fd, &batch, type) < 0 || bo_new(fd, &target, type) < 0) {
        EXPECT("buffers", 0, "errno=%d %s", errno, strerror(errno));
        return;
    }
    while (rounds < STORE_ROUNDS && store_once(fd, &batch, &target, MARKER | rounds) == 0)
        rounds++;
    EXPECT("store", rounds == STORE_ROUNDS, "%d/%d llc=%d errno=%d", rounds, STORE_ROUNDS, llc,
           rounds == STORE_ROUNDS ? 0 : errno);
    measure_resets(fd);
}

int main(int argc, char **argv)
{
    char path[32];
    long expected = argc > 1 ? strtol(argv[1], NULL, 0) : 0;
    int fd = open_i915(path, sizeof path);
    if (fd < 0) {
        FAIL("device", "no i915 device below /dev/dri");
        return 2;
    }
    PASS("device", "%s", path);
    measure_identity(fd, expected);
    measure_engines(fd);
    measure_topology(fd);
    measure_memory(fd);
    int m5 = failures == 0;
    EXPECT("m5", m5, "%s", m5 ? "identity and queries" : "see above");
    int before = failures;
    measure_store(fd);
    EXPECT("m6", failures == before, "%s", failures == before ? "stores from ring 3" : "see above");
    close(fd);
    return failures ? 1 : 0;
}
