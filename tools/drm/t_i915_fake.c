/* SPDX-License-Identifier: GPL-2.0-only
 * Host stand-in for i915 under t_i915.c (linked with --wrap=open,ioctl,mmap): a Kaby Lake answer to the uAPI calls
 * the program makes, with a command parser that runs the batch. It checks what a real submission needs (softpinned
 * objects, batch last, render engine) but proves only the program's logic, not the hardware.
 * T_I915_FAULT=chipset|hang makes it misbehave for the counter-proofs.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include "drm.h"
#include "i915_drm.h"

#define FAKE_FD 1000
#define OBJECTS 8
#define OFFSET_SHIFT 20
#define CHIPSET 0x5916
#define REVISION 0x02
#define EUS_PER_SUBSLICE 8
#define SUBSLICES 3

int __real_open(const char *path, int flags, ...);
int __real_ioctl(int fd, unsigned long request, ...);
void *__real_mmap(void *addr, size_t len, int prot, int flags, int fd, off_t off);

static struct { uint32_t *map; size_t size; uint64_t at; } objects[OBJECTS];
static uint32_t next_handle = 1;
static int hung;

static int fault(const char *which)
{
    const char *set = getenv("T_I915_FAULT");
    return set && strcmp(set, which) == 0;
}

static int refuse(int code)
{
    errno = code;
    return -1;
}

int __wrap_open(const char *path, int flags, ...)
{
    if (strcmp(path, "/dev/dri/renderD128") == 0)
        return FAKE_FD;
    if (strncmp(path, "/dev/dri/", 9) == 0)
        return refuse(ENOENT);
    va_list ap;
    va_start(ap, flags);
    int mode = va_arg(ap, int);
    va_end(ap);
    return __real_open(path, flags, mode);
}

void *__wrap_mmap(void *addr, size_t len, int prot, int flags, int fd, off_t off)
{
    if (fd != FAKE_FD)
        return __real_mmap(addr, len, prot, flags, fd, off);
    uint32_t handle = (uint64_t)off >> OFFSET_SHIFT;
    if (handle == 0 || handle >= OBJECTS || len > objects[handle].size) {
        errno = EINVAL;
        return MAP_FAILED;
    }
    return objects[handle].map;
}

static int version(struct drm_version *v)
{
    if (v->name && v->name_len >= 4)
        memcpy(v->name, "i915", 4);
    v->name_len = 4;
    return 0;
}

static int getparam(struct drm_i915_getparam *gp)
{
    switch (gp->param) {
    case I915_PARAM_CHIPSET_ID: *gp->value = fault("chipset") ? 0x1234 : CHIPSET; return 0;
    case I915_PARAM_REVISION: *gp->value = REVISION; return 0;
    case I915_PARAM_HAS_LLC: *gp->value = 1; return 0;
    default: return refuse(EINVAL);
    }
}

static int engines(void *data, int cap)
{
    static const int classes[] = { I915_ENGINE_CLASS_RENDER, I915_ENGINE_CLASS_COPY, I915_ENGINE_CLASS_VIDEO,
                                   I915_ENGINE_CLASS_VIDEO_ENHANCE };
    int need = sizeof(struct drm_i915_query_engine_info) + 4 * sizeof(struct drm_i915_engine_info);
    struct drm_i915_query_engine_info *info = data;
    if (cap < need)
        return need;
    info->num_engines = 4;
    for (int i = 0; i < 4; i++)
        info->engines[i].engine.engine_class = classes[i];
    return need;
}

static int topology(void *data, int cap)
{
    int need = sizeof(struct drm_i915_query_topology_info) + 1 + 1 + SUBSLICES;
    struct drm_i915_query_topology_info *t = data;
    if (cap < need)
        return need;
    t->max_slices = 1;
    t->max_subslices = SUBSLICES;
    t->max_eus_per_subslice = EUS_PER_SUBSLICE;
    t->subslice_offset = 1;
    t->subslice_stride = 1;
    t->eu_offset = 2;
    t->eu_stride = 1;
    memset(t->data + t->eu_offset, 0xFF, SUBSLICES);
    return need;
}

static int memory_regions(void *data, int cap)
{
    int need = sizeof(struct drm_i915_query_memory_regions) + sizeof(struct drm_i915_memory_region_info);
    if (cap >= need)
        ((struct drm_i915_query_memory_regions *)data)->num_regions = 1;
    return need;
}

static int query(struct drm_i915_query *q)
{
    struct drm_i915_query_item *item = (void *)(uintptr_t)q->items_ptr;
    void *data = (void *)(uintptr_t)item->data_ptr;
    int cap = data ? item->length : 0;
    switch (item->query_id) {
    case DRM_I915_QUERY_ENGINE_INFO: item->length = engines(data, cap); return 0;
    case DRM_I915_QUERY_TOPOLOGY_INFO: item->length = topology(data, cap); return 0;
    case DRM_I915_QUERY_MEMORY_REGIONS: item->length = memory_regions(data, cap); return 0;
    default: item->length = -EINVAL; return 0;
    }
}

static int gem_create(struct drm_i915_gem_create *c)
{
    if (next_handle >= OBJECTS)
        return refuse(ENOMEM);
    objects[next_handle].map = calloc(1, c->size);
    objects[next_handle].size = c->size;
    c->handle = next_handle++;
    return objects[c->handle].map ? 0 : refuse(ENOMEM);
}

static uint32_t *dword_at(uint64_t address)
{
    for (int h = 1; h < (int)next_handle; h++)
        if (address >= objects[h].at && address - objects[h].at + 4 <= objects[h].size)
            return objects[h].map + (address - objects[h].at) / 4;
    return NULL;
}

/* MI_STORE_DWORD_IMM and MI_BATCH_BUFFER_END only; anything else or a wild address hangs the engine. */
static void run_batch(const uint32_t *cs, size_t dwords)
{
    size_t i = 0;
    while (i < dwords) {
        if (cs[i] == (0x0Au << 23))
            return;
        uint32_t *to = i + 3 < dwords && cs[i] == ((0x20u << 23) | 2)
                           ? dword_at(cs[i + 1] | (uint64_t)cs[i + 2] << 32)
                           : NULL;
        if (to == NULL || fault("hang")) {
            hung = 1;
            return;
        }
        *to = cs[i + 3];
        i += 4;
    }
    hung = 1;
}

static int execbuffer(struct drm_i915_gem_execbuffer2 *x)
{
    struct drm_i915_gem_exec_object2 *obj = (void *)(uintptr_t)x->buffers_ptr;
    uint64_t need = EXEC_OBJECT_PINNED | EXEC_OBJECT_SUPPORTS_48B_ADDRESS;
    if (x->buffer_count == 0 || (x->flags & I915_EXEC_RING_MASK) != I915_EXEC_RENDER || x->batch_len % 8)
        return refuse(EINVAL);
    for (uint32_t i = 0; i < x->buffer_count; i++) {
        if (obj[i].handle == 0 || obj[i].handle >= next_handle || (obj[i].flags & need) != need)
            return refuse(EINVAL);
        objects[obj[i].handle].at = obj[i].offset;
    }
    uint32_t batch = obj[x->buffer_count - 1].handle;
    run_batch(objects[batch].map + x->batch_start_offset / 4, x->batch_len / 4);
    return 0;
}

static int reset_stats(struct drm_i915_reset_stats *s)
{
    s->reset_count = hung;
    s->batch_active = hung;
    s->batch_pending = 0;
    return 0;
}

static int dispatch(unsigned long request, void *arg)
{
    switch (request) {
    case DRM_IOCTL_VERSION: return version(arg);
    case DRM_IOCTL_I915_GETPARAM: return getparam(arg);
    case DRM_IOCTL_I915_QUERY: return query(arg);
    case DRM_IOCTL_I915_GEM_CREATE: return gem_create(arg);
    case DRM_IOCTL_I915_GEM_MMAP_OFFSET: {
        struct drm_i915_gem_mmap_offset *m = arg;
        m->offset = (uint64_t)m->handle << OFFSET_SHIFT;
        return 0;
    }
    case DRM_IOCTL_I915_GEM_EXECBUFFER2: return execbuffer(arg);
    case DRM_IOCTL_I915_GEM_WAIT: return hung ? refuse(ETIME) : 0;
    case DRM_IOCTL_I915_GET_RESET_STATS: return reset_stats(arg);
    default: return refuse(EINVAL);
    }
}

int __wrap_ioctl(int fd, unsigned long request, ...)
{
    va_list ap;
    va_start(ap, request);
    void *arg = va_arg(ap, void *);
    va_end(ap);
    return fd == FAKE_FD ? dispatch(request, arg) : __real_ioctl(fd, request, arg);
}
