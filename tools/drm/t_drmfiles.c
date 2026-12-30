/* SPDX-License-Identifier: GPL-2.0-only
 * Ring-3 suite of the gate drmfiles: /dev/dri served by a Linux render driver module (package lkpi-fakeuapi) through the
 * kernel's DRM core. Modes: (none) the suite, "hold" keeps a descriptor open (unload must be refused), "gone" after the
 * unload (the nodes are the core's again). Every positive check has a refusal next to it. */
#define TNAME "t_drmfiles"
#include "../unterbau/t.h"
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <time.h>
#include "../../compat/linuxkpi/gembridge/qemu/fakeuapi.h"

#define CARD "/dev/dri/card0"
#define RENDER "/dev/dri/renderD128"
#define IOC(dir, nr, size) (((unsigned)(dir) << 30) | ((unsigned)(size) << 16) | (0x64u << 8) | (unsigned)(nr))
#define DRIVER_NR(nr) (0x40u + (nr))
#define NR_VERSION 0x00
#define NR_GEM_CLOSE 0x09
#define NR_PRIME_TO_FD 0x2D
#define NR_PRIME_FROM_FD 0x2E
#define NR_SYNCOBJ_CREATE 0xBF
#define NR_SYNCOBJ_TO_FD 0xC1
#define NR_SYNCOBJ_FROM_FD 0xC2
#define NR_SYNCOBJ_WAIT 0xC3
#define NR_SYNCOBJ_SIGNAL 0xC5
#define EXPORT_SYNC_FILE 1u
#define BO_BYTES 16384u
#define PAGE_BYTES 4096u
#define MS 1000000ull
#define SHARE_VALUE 0xC0DE0042u
#define KERNEL_ADDRESS 0xffff800000100000ull

struct version { int major, minor, patch; size_t name_len; char *name; size_t date_len; char *date; size_t desc_len; char *desc; };
struct gem_close { uint32_t handle, pad; };
struct prime { uint32_t handle, flags; int32_t fd; };
/* linux/dma-buf.h (musl brings no kernel headers) */
#define DMA_BUF_SYNC_START 0u
#define DMA_BUF_SYNC_READ 1u
#define DMA_BUF_SYNC_END 4u
struct dma_buf_export_sync_file { uint32_t flags; int32_t fd; };
#define DMA_BUF_IOCTL_SYNC _IOW('b', 0, uint64_t)
#define DMA_BUF_IOCTL_EXPORT_SYNC_FILE _IOWR('b', 2, struct dma_buf_export_sync_file)
struct so_create { uint32_t handle, flags; };
struct so_fd { uint32_t handle, flags; int32_t fd; uint32_t pad; };
struct so_wait { uint64_t handles; int64_t timeout; uint32_t count, flags, first, pad; uint64_t deadline; };
struct so_array { uint64_t handles; uint32_t count, pad; };

static int drm(int fd, unsigned nr, void *arg, size_t size) { return ioctl(fd, IOC(3, nr, size), arg); }
#define DRM(fd, nr, arg) drm(fd, nr, arg, sizeof *(arg))
#define DRV(fd, nr, arg) drm(fd, DRIVER_NR(nr), arg, sizeof *(arg))

static uint64_t now_ns(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec * 1000 * MS + (uint64_t)t.tv_nsec;
}

static int gem_close(int fd, uint32_t handle)
{
    struct gem_close c = { .handle = handle };
    return ioctl(fd, IOC(1, NR_GEM_CLOSE, sizeof c), &c);
}

static int getparam(int fd, unsigned param, int *value)
{
    struct fakegc_getparam g = { .param = param, .value = (uintptr_t)value };
    return DRV(fd, FAKEGC_NR_GETPARAM, &g);
}

static int live_page_buffers(int fd)
{
    int value = -1;
    return getparam(fd, FAKEGC_PARAM_PAGE_BUFFERS, &value) ? -1 : value;
}

static uint32_t gem_new(int fd, unsigned kind)
{
    struct fakegc_gem_create c = { .size = BO_BYTES, .kind = kind };
    return DRV(fd, FAKEGC_NR_GEM_CREATE, &c) ? 0 : c.handle;
}

static uint64_t gem_offset(int fd, uint32_t handle)
{
    struct fakegc_gem_map m = { .handle = handle };
    return DRV(fd, FAKEGC_NR_GEM_MMAP_OFFSET, &m) ? 0 : m.offset;
}

static uint32_t *gem_map(int fd, uint64_t offset)
{
    void *p = mmap(0, BO_BYTES, PROT_READ | PROT_WRITE, MAP_SHARED, fd, (off_t)offset);
    return p == MAP_FAILED ? 0 : p;
}

static void check_version(int fd, const char *name)
{
    char text[16] = { 0 };
    struct version v = { .name_len = sizeof text - 1, .name = text };
    int rc = DRM(fd, NR_VERSION, &v);
    CHECK(name, rc == 0 && strcmp(text, "fakegc") == 0, "rc=%d errno=%d name='%s'", rc, errno, text);
}

static void check_pointers(int fd)
{
    struct version v = { .name_len = 8, .name = (char *)(uintptr_t)KERNEL_ADDRESS };
    int rc = DRM(fd, NR_VERSION, &v);
    CHECK("version_kernel_pointer_refused", rc != 0 && errno == EFAULT, "rc=%d errno=%d", rc, errno);
    int vendor = 0;
    rc = getparam(fd, FAKEGC_PARAM_VENDOR, &vendor);
    CHECK("getparam_vendor", rc == 0 && vendor == FAKEGC_VENDOR_VALUE, "rc=%d errno=%d value=%x", rc, errno, vendor);
    rc = getparam(fd, 999, &vendor);
    CHECK("getparam_unknown_refused", rc != 0 && errno == EINVAL, "rc=%d errno=%d", rc, errno);
    rc = getparam(fd, FAKEGC_PARAM_VENDOR, (int *)(uintptr_t)KERNEL_ADDRESS);
    CHECK("getparam_kernel_pointer_refused", rc != 0 && errno == EFAULT, "rc=%d errno=%d", rc, errno);
    rc = getparam(fd, FAKEGC_PARAM_VENDOR, (int *)(uintptr_t)0x10);
    CHECK("getparam_unmapped_pointer_refused", rc != 0 && errno == EFAULT, "rc=%d errno=%d", rc, errno);
}

/* Two mappings of one handle show the same memory; a descriptor without the handle may not map it. */
static void check_gem(int fd, int other, unsigned kind, const char *mapped, const char *foreign)
{
    uint32_t h = gem_new(fd, kind);
    uint64_t off = gem_offset(fd, h);
    uint32_t *a = gem_map(fd, off), *b = gem_map(fd, off);
    int same = 0;
    if (a && b) {
        a[0] = SHARE_VALUE;
        a[BO_BYTES / 4 - 1] = kind + 7;
        same = b[0] == SHARE_VALUE && b[BO_BYTES / 4 - 1] == kind + 7;
    }
    CHECK(mapped, h && off && same, "handle=%u off=%llx a=%p b=%p errno=%d", h, (unsigned long long)off, (void *)a, (void *)b, errno);
    uint32_t *c = gem_map(other, off);
    CHECK(foreign, !c, "mapped without a handle");
    if (a)
        munmap(a, BO_BYTES);
    if (b)
        munmap(b, BO_BYTES);
    gem_close(fd, h);
}

/* The driver's pages are scattered: each one has to show up at its place in the mapping. */
static void check_page_order(int fd)
{
    uint32_t h = gem_new(fd, FAKEGC_BO_PAGES);
    uint32_t *map = gem_map(fd, gem_offset(fd, h));
    int seen = -1;
    for (unsigned page = 0; map && page < BO_BYTES / PAGE_BYTES; page++)
        map[page * PAGE_BYTES / 4] = page + 1;
    int rc = getparam(fd, FAKEGC_PARAM_PAGES_IN_ORDER, &seen);
    CHECK("gem_mmap_scattered_pages", map && rc == 0 && seen == BO_BYTES / PAGE_BYTES, "map=%p rc=%d seen=%d", (void *)map, rc, seen);
    if (map)
        munmap(map, BO_BYTES);
    gem_close(fd, h);
}

/* A mapping holds the buffer: closing the handle must not free the pages under it. */
// above both former limits of the kernel: 256 driver mappings and, with the objects the system holds, the old 512
#define MANY_BUFFERS 320
#define MANY_BYTES (9 * PAGE_BYTES)

/* Buffers spread over the driver's memory: every page of every one is mapped and is its own. */
static void check_many_buffers(int fd)
{
    static uint32_t *map[MANY_BUFFERS];
    uint32_t handle[MANY_BUFFERS];
    int made = 0, wrong = 0;
    for (; made < MANY_BUFFERS; made++) {
        struct fakegc_gem_create c = { .size = MANY_BYTES, .kind = FAKEGC_BO_PAGES };
        if (DRV(fd, FAKEGC_NR_GEM_CREATE, &c)) break;
        handle[made] = c.handle;
        map[made] = mmap(0, MANY_BYTES, PROT_READ | PROT_WRITE, MAP_SHARED, fd, (off_t)gem_offset(fd, c.handle));
        if (map[made] == MAP_FAILED) {
            gem_close(fd, c.handle);
            break;
        }
        for (unsigned page = 0; page < MANY_BYTES / PAGE_BYTES; page++) map[made][page * PAGE_BYTES / 4] = made * 16 + page;
    }
    int err = errno;
    for (int i = 0; i < made; i++) {
        for (unsigned page = 0; page < MANY_BYTES / PAGE_BYTES; page++) wrong += map[i][page * PAGE_BYTES / 4] != i * 16 + page;
        munmap(map[i], MANY_BYTES);
        gem_close(fd, handle[i]);
    }
    CHECK("gem_mmap_many_buffers", made == MANY_BUFFERS && wrong == 0, "made=%d wrong=%d errno=%d", made, wrong, err);
}

static void check_gem_lifetime(int fd)
{
    int before = live_page_buffers(fd);
    uint32_t h = gem_new(fd, FAKEGC_BO_PAGES);
    uint32_t *map = gem_map(fd, gem_offset(fd, h));
    if (map)
        map[1] = SHARE_VALUE;
    int closed = gem_close(fd, h);
    int while_mapped = live_page_buffers(fd);
    CHECK("gem_close_keeps_mapped_buffer", map && closed == 0 && while_mapped == before + 1 && map[1] == SHARE_VALUE,
          "closed=%d live=%d before=%d", closed, while_mapped, before);
    int again = gem_close(fd, h);
    CHECK("gem_close_twice_refused", again != 0 && errno == EINVAL, "rc=%d errno=%d", again, errno);
    if (map)
        munmap(map, BO_BYTES);
    int after = live_page_buffers(fd);
    CHECK("gem_unmap_releases_buffer", after == before, "live=%d before=%d", after, before);
}

static int prime_export(int fd, uint32_t handle)
{
    struct prime p = { .handle = handle, .flags = O_CLOEXEC | O_RDWR, .fd = -1 };
    return DRM(fd, NR_PRIME_TO_FD, &p) ? -1 : p.fd;
}

static uint32_t prime_import(int fd, int dmabuf)
{
    struct prime p = { .fd = dmabuf };
    return DRM(fd, NR_PRIME_FROM_FD, &p) ? 0 : p.handle;
}

/* The child opens the node itself, imports the inherited dma-buf and writes what the parent then reads. */
static int child_writes(int dmabuf)
{
    pid_t child = fork();
    if (child == 0) {
        int fd = open(RENDER, O_RDWR);
        uint32_t *map = gem_map(fd, gem_offset(fd, prime_import(fd, dmabuf)));
        if (!map)
            _exit(1);
        map[2] = SHARE_VALUE + 1;
        _exit(0);
    }
    int status = -1;
    waitpid(child, &status, 0);
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

static void check_prime_kind(int fd, int other, unsigned kind, const char *shared)
{
    uint32_t h = gem_new(fd, kind);
    uint32_t *mine = gem_map(fd, gem_offset(fd, h));
    int dmabuf = prime_export(fd, h);
    uint32_t imported = prime_import(other, dmabuf);
    uint32_t *theirs = gem_map(other, gem_offset(other, imported));
    int same = 0;
    if (mine && theirs) {
        mine[0] = SHARE_VALUE;
        same = theirs[0] == SHARE_VALUE;
    }
    int status = child_writes(dmabuf);
    CHECK(shared, dmabuf >= 0 && imported && same && status == 0 && mine && mine[2] == SHARE_VALUE + 1,
          "dmabuf=%d imported=%u same=%d child=%d errno=%d", dmabuf, imported, same, status, errno);
    CHECK("prime_fd_is_cloexec", (fcntl(dmabuf, F_GETFD) & FD_CLOEXEC) != 0, "flags=%d", fcntl(dmabuf, F_GETFD));
    if (mine)
        munmap(mine, BO_BYTES);
    if (theirs)
        munmap(theirs, BO_BYTES);
    close(dmabuf);
    gem_close(fd, h);
    gem_close(other, imported);
}

/* What Mesa and the compositor do with the descriptor itself: size, readiness, CPU access, mapping, fences as a sync file. */
static void check_dmabuf_file(int fd)
{
    uint32_t h = gem_new(fd, FAKEGC_BO_PAGES);
    uint32_t *mine = gem_map(fd, gem_offset(fd, h));
    int dmabuf = prime_export(fd, h);
    off_t size = lseek(dmabuf, 0, SEEK_END);
    CHECK("dmabuf_seek_tells_size", size == BO_BYTES, "size=%lld errno=%d", (long long)size, errno);
    struct pollfd p = { .fd = dmabuf, .events = POLLIN };
    int ready = poll(&p, 1, 0);
    CHECK("dmabuf_idle_is_readable", ready == 1 && (p.revents & POLLIN), "rc=%d revents=%x", ready, p.revents);
    uint32_t *shared = mmap(0, BO_BYTES - 100, PROT_READ, MAP_SHARED, dmabuf, 0);
    if (mine)
        mine[BO_BYTES / 4 - 1] = SHARE_VALUE;
    CHECK("dmabuf_mmap", mine && shared != MAP_FAILED && shared[BO_BYTES / 4 - 1] == SHARE_VALUE, "map=%p errno=%d", (void *)shared, errno);
    void *beyond = mmap(0, BO_BYTES, PROT_READ, MAP_SHARED, dmabuf, PAGE_BYTES);
    CHECK("dmabuf_mmap_beyond_refused", beyond == MAP_FAILED, "map=%p", beyond);
    uint64_t begin = DMA_BUF_SYNC_START | DMA_BUF_SYNC_READ, end = DMA_BUF_SYNC_END | DMA_BUF_SYNC_READ;
    int rc = ioctl(dmabuf, DMA_BUF_IOCTL_SYNC, &begin) | ioctl(dmabuf, DMA_BUF_IOCTL_SYNC, &end);
    CHECK("dmabuf_sync", rc == 0, "rc=%d errno=%d", rc, errno);
    struct dma_buf_export_sync_file fence = { .flags = DMA_BUF_SYNC_READ, .fd = -1 };
    rc = ioctl(dmabuf, DMA_BUF_IOCTL_EXPORT_SYNC_FILE, &fence);
    CHECK("dmabuf_export_sync_file", rc == 0 && fence.fd >= 0 && fcntl(fence.fd, F_GETFD) >= 0, "rc=%d fd=%d errno=%d", rc, fence.fd, errno);
    close(fence.fd);
    if (mine)
        munmap(mine, BO_BYTES);
    if (shared != MAP_FAILED)
        munmap(shared, BO_BYTES);
    close(dmabuf);
    gem_close(fd, h);
}

static void check_prime(int fd, int other)
{
    check_prime_kind(fd, other, FAKEGC_BO_CORE, "prime_share_core_buffer");
    check_prime_kind(fd, other, FAKEGC_BO_PAGES, "prime_share_page_buffer");
    int pipes[2] = { -1, -1 };
    if (pipe(pipes) == 0) {
        struct prime p = { .fd = pipes[0] };
        int rc = DRM(fd, NR_PRIME_FROM_FD, &p);
        CHECK("prime_import_pipe_refused", rc != 0 && (errno == EBADF || errno == EINVAL), "rc=%d errno=%d", rc, errno);
        close(pipes[0]);
        close(pipes[1]);
    }
    struct prime bad = { .handle = 999, .flags = O_CLOEXEC, .fd = -1 };
    int rc = DRM(fd, NR_PRIME_TO_FD, &bad);
    CHECK("prime_export_unknown_refused", rc != 0 && errno == ENOENT, "rc=%d errno=%d", rc, errno);
}

static uint32_t syncobj(int fd)
{
    struct so_create c = { 0 };
    return DRM(fd, NR_SYNCOBJ_CREATE, &c) ? 0 : c.handle;
}

static int syncobj_wait(int fd, uint32_t h, uint64_t ms)
{
    struct so_wait w = { .handles = (uintptr_t)&h, .count = 1, .timeout = ms ? (int64_t)(now_ns() + ms * MS) : 0 };
    return DRM(fd, NR_SYNCOBJ_WAIT, &w);
}

static void check_syncobj(int fd, int other)
{
    uint32_t h = syncobj(fd);
    struct so_fd out = { .handle = h, .fd = -1 };
    int rc = DRM(fd, NR_SYNCOBJ_TO_FD, &out);
    struct so_fd in = { .fd = out.fd };
    int rc2 = DRM(other, NR_SYNCOBJ_FROM_FD, &in);
    CHECK("syncobj_share", h && rc == 0 && rc2 == 0 && in.handle, "h=%u rc=%d rc2=%d errno=%d", h, rc, rc2, errno);
    /* A sync object without a fence is refused at once (no WAIT_FOR_SUBMIT). */
    int empty = syncobj_wait(other, in.handle, 0);
    CHECK("syncobj_unsignaled_refused", empty != 0 && (errno == EINVAL || errno == ETIME), "rc=%d errno=%d", empty, errno);
    struct so_array sig = { .handles = (uintptr_t)&h, .count = 1 };
    int signaled = DRM(fd, NR_SYNCOBJ_SIGNAL, &sig);
    int waited = syncobj_wait(other, in.handle, 1000);
    CHECK("syncobj_signal_seen_by_importer", signaled == 0 && waited == 0, "signal=%d wait=%d errno=%d", signaled, waited, errno);
    close(out.fd);
}

static void check_fence(int fd)
{
    uint32_t h = syncobj(fd);
    struct fakegc_fence_args late = { .syncobj = h, .delay_ms = 300 };
    uint64_t start = now_ns();
    int armed = DRV(fd, FAKEGC_NR_FENCE, &late);
    struct so_fd out = { .handle = h, .flags = EXPORT_SYNC_FILE, .fd = -1 };
    int rc = DRM(fd, NR_SYNCOBJ_TO_FD, &out);
    struct pollfd p = { .fd = out.fd, .events = POLLIN };
    int early = poll(&p, 1, 0);
    int late_ready = poll(&p, 1, 3000);
    uint64_t took = now_ns() - start;
    CHECK("sync_file_poll_waits_for_fence", armed == 0 && rc == 0 && early == 0 && late_ready == 1 && took >= 200 * MS,
          "armed=%d rc=%d early=%d late=%d ms=%llu errno=%d", armed, rc, early, late_ready, (unsigned long long)(took / MS), errno);
    close(out.fd);
    struct fakegc_fence_args again = { .syncobj = h, .delay_ms = 200 };
    start = now_ns();
    armed = DRV(fd, FAKEGC_NR_FENCE, &again);
    int short_wait = syncobj_wait(fd, h, 20);
    int short_errno = errno;
    int long_wait = syncobj_wait(fd, h, 3000);
    took = now_ns() - start;
    CHECK("syncobj_wait_deadline", armed == 0 && short_wait != 0 && short_errno == ETIME && long_wait == 0 && took < 2000 * MS,
          "armed=%d short=%d errno=%d long=%d ms=%llu", armed, short_wait, short_errno, long_wait, (unsigned long long)(took / MS));
}

static int driver_wait(int fd, struct fakegc_wait_args *wait) { return DRV(fd, FAKEGC_NR_WAIT, wait); }

/* The longest time a process next to the waiting one was kept from reading a file. */
struct reader {
    volatile int stop;
    volatile unsigned reads;
    volatile uint64_t longest_ns;
};

static void read_files_until_stopped(struct reader *r)
{
    char byte;
    uint64_t last = now_ns();
    while (!r->stop) {
        int fd = open("/t/s.sh", O_RDONLY);
        if (fd >= 0 && read(fd, &byte, 1) == 1)
            r->reads++;
        close(fd);
        uint64_t now = now_ns();
        if (now - last > r->longest_ns)
            r->longest_ns = now - last;
        last = now;
        usleep(1000);
    }
}

static void check_wait(int fd)
{
    struct so_create so = { 0 };
    DRM(fd, NR_SYNCOBJ_CREATE, &so);
    struct reader *r = mmap(0, sizeof *r, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    pid_t child = fork();
    if (child == 0) {
        read_files_until_stopped(r);
        _exit(0);
    }
    usleep(50 * 1000);
    struct fakegc_fence_args later = { .syncobj = so.handle, .delay_ms = 400 };
    int armed = DRV(fd, FAKEGC_NR_FENCE, &later);
    unsigned before = r->reads;
    int waited = syncobj_wait(fd, so.handle, 3000);
    unsigned during = r->reads - before;
    r->stop = 1;
    waitpid(child, 0, 0);
    CHECK("wait_leaves_files_usable", armed == 0 && waited == 0 && during >= 10 && r->longest_ns < 150 * MS,
          "armed=%d waited=%d reads=%u longest_ms=%llu", armed, waited, during, (unsigned long long)(r->longest_ns / MS));

    armed = DRV(fd, FAKEGC_NR_FENCE, &later);
    struct fakegc_wait_args w = { .syncobj = so.handle, .timeout_ns = 100 * MS };
    uint64_t start = now_ns();
    int rc = driver_wait(fd, &w), err = errno;
    uint64_t took = now_ns() - start;
    CHECK("wait_relative_timeout", armed == 0 && rc != 0 && err == ETIME && w.timeout_ns == 0 && w.attempts > 1 && took >= 90 * MS && took < 350 * MS,
          "armed=%d rc=%d errno=%d left=%lld attempts=%u ms=%llu", armed, rc, err, w.timeout_ns, w.attempts, (unsigned long long)(took / MS));
    /* A job of a few hundred microseconds must not cost a millisecond. The driver counts in jiffies of 4 ms and gives up once
     * less than one is left, after 3 ms here: naps of a millisecond allow four looks at most. The best of some tries: a busy
     * host makes every nap longer. */
    unsigned looks = 0;
    for (int i = 0; i < 10; i++) {
        w = (struct fakegc_wait_args){ .syncobj = so.handle, .timeout_ns = 7 * MS };
        driver_wait(fd, &w);
        if (w.attempts > looks) looks = w.attempts;
    }
    CHECK("wait_looks_again_early", looks > 4, "looks=%u", looks);
    w = (struct fakegc_wait_args){ .syncobj = so.handle, .timeout_ns = 3000 * MS };
    rc = driver_wait(fd, &w);
    CHECK("wait_relative_completes", rc == 0 && w.timeout_ns > 0 && w.attempts > 1, "rc=%d errno=%d left=%lld attempts=%u", rc, errno, w.timeout_ns, w.attempts);
}

static void check_events(int fd)
{
    struct fakegc_uapi_event ev = { 0 };
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
    ssize_t n = read(fd, &ev, sizeof ev);
    CHECK("read_empty_is_eagain", n < 0 && errno == EAGAIN, "n=%zd errno=%d", n, errno);
    struct pollfd p = { .fd = fd, .events = POLLIN };
    CHECK("poll_empty_is_quiet", poll(&p, 1, 0) == 0, "revents=%x", p.revents);
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) & ~O_NONBLOCK);
    struct fakegc_event_args later = { .cookie = 0x1122334455ull, .delay_ms = 200 };
    uint64_t start = now_ns();
    int armed = DRV(fd, FAKEGC_NR_EVENT, &later);
    n = read(fd, &ev, sizeof ev);
    uint64_t took = now_ns() - start;
    CHECK("read_blocks_until_event", armed == 0 && n == (ssize_t)sizeof ev && ev.type == FAKEGC_EVENT_TYPE && ev.cookie == later.cookie && took >= 150 * MS,
          "armed=%d n=%zd type=%x cookie=%llx ms=%llu errno=%d", armed, n, ev.type, ev.cookie, (unsigned long long)(took / MS), errno);
    later.cookie = 7;
    armed = DRV(fd, FAKEGC_NR_EVENT, &later);
    int ready = poll(&p, 1, 3000);
    n = read(fd, &ev, sizeof ev);
    CHECK("poll_wakes_for_event", armed == 0 && ready == 1 && n == (ssize_t)sizeof ev && ev.cookie == 7, "armed=%d ready=%d n=%zd", armed, ready, n);
}

#include "t_shmexport.h"

static int suite(void)
{
    int card = open(CARD, O_RDWR), a = open(RENDER, O_RDWR), b = open(RENDER, O_RDWR);
    CHECK("open_nodes", card >= 0 && a >= 0 && b >= 0, "card=%d a=%d b=%d errno=%d", card, a, b, errno);
    check_version(card, "version_card");
    check_version(a, "version_render");
    check_pointers(a);
    check_gem(a, b, FAKEGC_BO_CORE, "gem_mmap_core_buffer", "gem_mmap_core_without_handle_refused");
    check_gem(a, b, FAKEGC_BO_PAGES, "gem_mmap_page_buffer", "gem_mmap_page_without_handle_refused");
    check_page_order(a);
    check_many_buffers(a);
    check_gem_lifetime(a);
    check_prime(a, b);
    check_dmabuf_file(a);
    check_shm_export(a);
    check_syncobj(a, b);
    check_fence(a);
    check_wait(a);
    check_events(a);
    close(a);
    close(b);
    close(card);
    int again = open(RENDER, O_RDWR);
    CHECK("closed_files_release_buffers", live_page_buffers(again) == 0, "live=%d", live_page_buffers(again));
    close(again);
    printf("DRMF_DONE\n");
    return 0;
}

static int hold(void)
{
    int fd = open(RENDER, O_RDWR);
    printf("DRMF_HOLD %d\n", fd >= 0);
    fflush(stdout);
    sleep(6);
    close(fd);
    return fd < 0;
}

static int gone(void)
{
    char text[16] = { 0 };
    struct version v = { .name_len = sizeof text - 1, .name = text };
    int fd = open(RENDER, O_RDWR);
    int rc = DRM(fd, NR_VERSION, &v);
    CHECK("core_serves_without_driver", fd >= 0 && rc == 0 && strcmp(text, "fakegc") != 0, "fd=%d rc=%d name='%s'", fd, rc, text);
    int vendor = 0;
    rc = getparam(fd, FAKEGC_PARAM_VENDOR, &vendor);
    CHECK("core_refuses_driver_ioctl", rc != 0, "rc=%d value=%x", rc, vendor);
    return 0;
}

int main(int argc, char **argv)
{
    if (argc > 1 && !strcmp(argv[1], "hold"))
        return hold();
    if (argc > 1 && !strcmp(argv[1], "gone"))
        return gone();
    return suite();
}
