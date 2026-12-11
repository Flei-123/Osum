// SPDX-License-Identifier: GPL-2.0-only
/* Guest test of the generic GPU core (BO placement, VM_BIND, queue, submit, fence) on refgpu.
 * Run by tools/drm/gpucore.sh with the boot word `refgpu`. */
#define TNAME "t_gpucore"
#include "../unterbau/t.h"
#include <fcntl.h>
#include <stdint.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#define IOWR(nr, sz) ((3u << 30) | ((unsigned)(sz) << 16) | (0x64u << 8) | (nr))
#define NS 1000000000ull
#define MS 1000000ull

#define GC_DEVICE_QUERY 0x60
#define GC_BO_CREATE 0x61
#define GC_VM_CREATE 0x62
#define GC_VM_DESTROY 0x63
#define GC_VM_BIND 0x64
#define GC_QUEUE_CREATE 0x65
#define GC_QUEUE_DESTROY 0x66
#define GC_QUEUE_QUERY 0x67
#define GC_EXEC 0x68
#define SYNCOBJ_CREATE 0xBF
#define SYNCOBJ_WAIT 0xC3
#define SYNCOBJ_SIGNAL 0xC5
#define PRIME_TO_FD 0x2D
#define PRIME_FROM_FD 0x2E
#define WAIT_FOR_SUBMIT 2u
#define PRIME_FLAGS 0x80002u

#define PLACE_SYSTEM 1u
#define PLACE_VRAM 2u
#define BIND_MAP 0u
#define BIND_UNMAP 1u
#define STATUS_FAULT 1u
#define STATUS_TIMEOUT 4u
#define REFGPU_VENDOR 0x4F53u
#define FAMILY_REFGPU 1u
/* The same suite runs against the fake linuxkpi backend (compat/linuxkpi/gembridge/qemu/fakegc.c, gate gcbridge). */
#ifdef GC_BACKEND_LKPI
#define EXPECT_VENDOR 0x4C4Bu
#define EXPECT_FAMILY 2u
#else
#define EXPECT_VENDOR REFGPU_VENDOR
#define EXPECT_FAMILY FAMILY_REFGPU
#endif

#define OP_STORE 0x01u
#define OP_FILL 0x02u
#define OP_COPY 0x03u
#define OP_HANG 0x04u
#define OP_END 0x0Fu

#define BO_BYTES 8192u
#define DATA_VA 0x100000ull
#define CMD_VA 0x200000ull
#define UNBOUND_VA 0x900000ull
#define FILL_VALUE 0xA5A50001u
#define STORE_VALUE 0x12345678u
#define SHARE_VALUE 0xC0DE0042u

struct dev_query { uint32_t vendor, device, va_bits, engines, family, pad, vms, queues, jobs, binds, bos, pad2; uint64_t pad3[2]; };
struct bo_create { uint64_t size; uint32_t placement, flags, handle, pad; uint64_t offset; };
struct vm_create { uint32_t flags, vm; };
/* VM_DESTROY and QUEUE_DESTROY take the object id in the first word. */
struct destroy_arg { uint32_t id, pad; };
struct vm_bind { uint32_t vm, op, handle, pad; uint64_t bo_offset, va, range; };
struct queue_create { uint32_t vm, engine_class, priority, queue; };
struct queue_query { uint32_t queue, guilty, fault, completed; };
struct exec { uint32_t queue, num_waits; uint64_t cmd_va; uint32_t cmd_dwords, signal; uint64_t waits, signal_point; uint32_t seqno, pad; };
struct so_create { uint32_t handle, flags; };
struct so_wait { uint64_t handles; int64_t timeout; uint32_t count, flags, first, pad; uint64_t deadline; };
struct so_array { uint64_t handles; uint32_t count, pad; };
struct prime { uint32_t handle, flags; int32_t fd; };

struct gpu { int fd; uint32_t vm, data, cmd; uint32_t *data_map, *cmd_map; };

static int dio(int fd, unsigned nr, void *p, size_t sz) { return ioctl(fd, IOWR(nr, sz), p); }
#define DIO(fd, nr, p) dio(fd, nr, p, sizeof *(p))

static uint64_t now_ns(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * NS + t.tv_nsec; }

static uint32_t syncobj(int fd)
{
    struct so_create c = { 0 };
    return DIO(fd, SYNCOBJ_CREATE, &c) == 0 ? c.handle : 0;
}

static int fence_wait(int fd, uint32_t h, uint64_t ms)
{
    struct so_wait w = { .handles = (uintptr_t)&h, .timeout = (int64_t)(now_ns() + ms * MS), .count = 1, .flags = WAIT_FOR_SUBMIT };
    return DIO(fd, SYNCOBJ_WAIT, &w);
}

static uint32_t bo_new(int fd, uint32_t placement, uint32_t **map)
{
    struct bo_create c = { .size = BO_BYTES, .placement = placement };
    if (DIO(fd, GC_BO_CREATE, &c) != 0)
        return 0;
    void *m = mmap(0, BO_BYTES, PROT_READ | PROT_WRITE, MAP_SHARED, fd, (off_t)c.offset);
    *map = m == MAP_FAILED ? 0 : m;
    return c.handle;
}

static int bind(int fd, uint32_t vm, uint32_t op, uint32_t handle, uint64_t va)
{
    struct vm_bind b = { .vm = vm, .op = op, .handle = handle, .va = va, .range = BO_BYTES };
    return DIO(fd, GC_VM_BIND, &b);
}

static uint32_t queue_new(int fd, uint32_t vm)
{
    struct queue_create q = { .vm = vm };
    return DIO(fd, GC_QUEUE_CREATE, &q) == 0 ? q.queue : 0;
}

static int queue_query(int fd, uint32_t q, struct queue_query *out)
{
    *out = (struct queue_query){ .queue = q };
    return DIO(fd, GC_QUEUE_QUERY, out);
}

static int submit(int fd, uint32_t q, uint32_t dwords, uint32_t signal, uint32_t *waits, uint32_t nwaits)
{
    struct exec e = { .queue = q, .num_waits = nwaits, .cmd_va = CMD_VA, .cmd_dwords = dwords, .signal = signal, .waits = (uintptr_t)waits };
    return DIO(fd, GC_EXEC, &e);
}

static uint32_t put_store(uint32_t *cmd, uint32_t at, uint64_t va, uint32_t v)
{
    cmd[at] = OP_STORE; cmd[at + 1] = (uint32_t)va; cmd[at + 2] = (uint32_t)(va >> 32); cmd[at + 3] = v;
    return at + 4;
}

static int gpu_open(struct gpu *g)
{
    g->fd = open("/dev/dri/renderD128", O_RDWR);
    struct vm_create v = { 0 };
    if (g->fd < 0 || DIO(g->fd, GC_VM_CREATE, &v) != 0)
        return -1;
    g->vm = v.vm;
    g->data = bo_new(g->fd, PLACE_VRAM, &g->data_map);
    g->cmd = bo_new(g->fd, PLACE_SYSTEM, &g->cmd_map);
    if (!g->data || !g->cmd || !g->data_map || !g->cmd_map)
        return -1;
    if (bind(g->fd, g->vm, BIND_MAP, g->data, DATA_VA) || bind(g->fd, g->vm, BIND_MAP, g->cmd, CMD_VA))
        return -1;
    return 0;
}

static void check_device(int fd, struct dev_query *base)
{
    struct dev_query d = { 0 };
    int r = DIO(fd, GC_DEVICE_QUERY, &d);
    CHECKC("gc_device_query", r == 0 && d.vendor == EXPECT_VENDOR && d.family == EXPECT_FAMILY && d.va_bits >= 32 && (d.engines & 1),
           "r=%d vendor=%x family=%u", r, d.vendor, d.family);
    *base = d;
}

static void check_objects(struct gpu *g)
{
    struct bo_create bad = { .size = BO_BYTES, .placement = 8 };
    CHECK("gc_bo_bad_placement_refused", DIO(g->fd, GC_BO_CREATE, &bad) != 0 && errno == EINVAL, "errno=%d", errno);
    CHECK("gc_bind_wrong_handle_refused", bind(g->fd, g->vm, BIND_MAP, 999, 0x400000) != 0 && errno == ENOENT, "errno=%d", errno);
    CHECK("gc_bind_wrong_vm_refused", bind(g->fd, 77, BIND_MAP, g->data, 0x400000) != 0 && errno == ENOENT, "errno=%d", errno);
    CHECK("gc_bind_overlap_refused", bind(g->fd, g->vm, BIND_MAP, g->data, DATA_VA + 4096) != 0 && errno == EINVAL, "errno=%d", errno);
    struct queue_create qv = { .vm = 99 };
    CHECK("gc_queue_wrong_vm_refused", DIO(g->fd, GC_QUEUE_CREATE, &qv) != 0 && errno == ENOENT, "errno=%d", errno);
    struct queue_create qc = { .vm = g->vm, .engine_class = 40 };
    CHECK("gc_queue_bad_class_refused", DIO(g->fd, GC_QUEUE_CREATE, &qc) != 0 && errno == EINVAL, "errno=%d", errno);
}

static void check_exec(struct gpu *g, uint32_t q)
{
    uint32_t *c = g->cmd_map, n = 0, s = syncobj(g->fd);
    c[n++] = OP_FILL; c[n++] = (uint32_t)DATA_VA; c[n++] = 0; c[n++] = 16; c[n++] = FILL_VALUE;
    n = put_store(c, n, DATA_VA + 64, STORE_VALUE);
    c[n++] = OP_COPY; c[n++] = (uint32_t)(DATA_VA + 128); c[n++] = 0; c[n++] = (uint32_t)DATA_VA; c[n++] = 0; c[n++] = 4;
    c[n++] = OP_END;
    int r = submit(g->fd, q, n, s, 0, 0);
    int w = fence_wait(g->fd, s, 1000);
    uint32_t *d = g->data_map;
    CHECK("gc_exec_runs_commands", r == 0 && w == 0 && d[0] == FILL_VALUE && d[15] == FILL_VALUE && d[16] == STORE_VALUE && d[32] == FILL_VALUE && d[35] == FILL_VALUE,
          "r=%d w=%d errno=%d d0=%x d16=%x d32=%x", r, w, errno, d[0], d[16], d[32]);
    CHECK("gc_exec_wrong_queue_refused", submit(g->fd, 55, n, 0, 0, 0) != 0 && errno == ENOENT, "errno=%d", errno);
    CHECK("gc_exec_wrong_signal_refused", submit(g->fd, q, n, 123, 0, 0) != 0 && errno == ENOENT, "errno=%d", errno);
    uint32_t badwait = 124;
    CHECK("gc_exec_wrong_wait_refused", submit(g->fd, q, n, 0, &badwait, 1) != 0 && errno == ENOENT, "errno=%d", errno);
}

static void check_dependency(struct gpu *g, uint32_t q)
{
    uint32_t gate = syncobj(g->fd), done = syncobj(g->fd);
    g->data_map[100] = 0;
    put_store(g->cmd_map, 0, DATA_VA + 400, STORE_VALUE);
    g->cmd_map[4] = OP_END;
    int r = submit(g->fd, q, 5, done, &gate, 1);
    int early = fence_wait(g->fd, done, 30);
    int early_errno = errno;
    uint32_t before = g->data_map[100];
    struct so_array a = { .handles = (uintptr_t)&gate, .count = 1 };
    struct queue_query qq;
    int sig = DIO(g->fd, SYNCOBJ_SIGNAL, &a);
    queue_query(g->fd, q, &qq);
    int late = fence_wait(g->fd, done, 1000);
    CHECK("gc_exec_waits_for_dependency", r == 0 && early != 0 && early_errno == ETIME && before == 0 && sig == 0 && late == 0 && g->data_map[100] == STORE_VALUE,
          "r=%d early=%d/%d before=%x late=%d after=%x", r, early, early_errno, before, late, g->data_map[100]);
}

static void check_fault(struct gpu *g)
{
    uint32_t q = queue_new(g->fd, g->vm), s = syncobj(g->fd);
    struct queue_query qq;
    put_store(g->cmd_map, 0, UNBOUND_VA, STORE_VALUE);
    g->cmd_map[4] = OP_END;
    int r = submit(g->fd, q, 5, s, 0, 0);
    int w = fence_wait(g->fd, s, 1000);
    int qr = queue_query(g->fd, q, &qq);
    CHECK("gc_unbound_va_faults", r == 0 && w == 0 && qr == 0 && qq.guilty == 1 && qq.fault == STATUS_FAULT,
          "r=%d w=%d guilty=%u fault=%u", r, w, qq.guilty, qq.fault);
    CHECK("gc_guilty_queue_refuses_exec", submit(g->fd, q, 5, 0, 0, 0) != 0 && errno == EIO, "errno=%d", errno);
}

static void check_timeout(struct gpu *g)
{
    uint32_t q = queue_new(g->fd, g->vm), s = syncobj(g->fd);
    struct queue_query qq;
    g->cmd_map[0] = OP_HANG;
    int r = submit(g->fd, q, 1, s, 0, 0);
    int w = fence_wait(g->fd, s, 50);
    CHECK("gc_fence_wait_times_out", r == 0 && w != 0 && errno == ETIME, "r=%d w=%d errno=%d", r, w, errno);
    usleep(400000);
    int qr = queue_query(g->fd, q, &qq);
    int after = fence_wait(g->fd, s, 100);
    CHECK("gc_hung_job_reset_by_scheduler", qr == 0 && qq.guilty == 1 && qq.fault == STATUS_TIMEOUT && after == 0,
          "qr=%d guilty=%u fault=%u after=%d", qr, qq.guilty, qq.fault, after);
}

static void check_unbind(struct gpu *g)
{
    uint32_t spare = 0, *spare_map = 0;
    spare = bo_new(g->fd, PLACE_SYSTEM, &spare_map);
    int m = bind(g->fd, g->vm, BIND_MAP, spare, 0x600000);
    int u = bind(g->fd, g->vm, BIND_UNMAP, 0, 0x600000);
    uint32_t q = queue_new(g->fd, g->vm), s = syncobj(g->fd);
    struct queue_query qq;
    put_store(g->cmd_map, 0, 0x600000, STORE_VALUE);
    g->cmd_map[4] = OP_END;
    submit(g->fd, q, 5, s, 0, 0);
    fence_wait(g->fd, s, 1000);
    queue_query(g->fd, q, &qq);
    CHECK("gc_unbind_removes_mapping", m == 0 && u == 0 && qq.fault == STATUS_FAULT && spare_map && spare_map[0] == 0,
          "m=%d u=%d fault=%u", m, u, qq.fault);
    CHECK("gc_unbind_twice_refused", bind(g->fd, g->vm, BIND_UNMAP, 0, 0x600000) != 0 && errno == ENOENT, "errno=%d", errno);
}

static void check_prime(struct gpu *g)
{
    struct prime ex = { .handle = g->data, .flags = PRIME_FLAGS };
    int e = DIO(g->fd, PRIME_TO_FD, &ex);
    struct gpu other = { 0 };
    int o = gpu_open(&other);
    struct prime im = { .fd = ex.fd };
    int i = DIO(other.fd, PRIME_FROM_FD, &im);
    int b = bind(other.fd, other.vm, BIND_MAP, im.handle, 0x700000);
    uint32_t q = queue_new(other.fd, other.vm), s = syncobj(other.fd);
    put_store(other.cmd_map, 0, 0x700000 + 200 * 4, SHARE_VALUE);
    other.cmd_map[4] = OP_END;
    int r = submit(other.fd, q, 5, s, 0, 0);
    int w = fence_wait(other.fd, s, 1000);
    CHECK("gc_dmabuf_shared_between_clients", e == 0 && o == 0 && i == 0 && b == 0 && r == 0 && w == 0 && g->data_map[200] == SHARE_VALUE,
          "e=%d o=%d i=%d b=%d r=%d w=%d v=%x", e, o, i, b, r, w, g->data_map[200]);
    close(ex.fd);
    close(other.fd);
}

static int same_counts(struct dev_query *a, struct dev_query *b)
{
    return a->vms == b->vms && a->queues == b->queues && a->jobs == b->jobs && a->binds == b->binds && a->bos == b->bos;
}

static void check_close_reaps(int fd)
{
    struct dev_query start = { 0 }, *base = &start;
    DIO(fd, GC_DEVICE_QUERY, &start);
    struct gpu g = { 0 };
    int o = gpu_open(&g);
    uint32_t q = queue_new(g.fd, g.vm), gate = syncobj(g.fd);
    g.cmd_map[0] = OP_HANG;
    int r1 = submit(g.fd, q, 1, syncobj(g.fd), 0, 0);
    int r2 = submit(g.fd, queue_new(g.fd, g.vm), 1, 0, &gate, 1);
    struct dev_query busy = { 0 }, after = { 0 };
    DIO(fd, GC_DEVICE_QUERY, &busy);
    close(g.fd);
    int a = DIO(fd, GC_DEVICE_QUERY, &after);
    CHECK("gc_closed_fd_reaps_everything", o == 0 && r1 == 0 && r2 == 0 && busy.jobs >= base->jobs + 2 && busy.binds >= base->binds + 2 && a == 0 && same_counts(&after, base),
          "o=%d r=%d/%d busy jobs=%u binds=%u after vms=%u queues=%u jobs=%u binds=%u bos=%u base vms=%u queues=%u jobs=%u binds=%u bos=%u",
          o, r1, r2, busy.jobs, busy.binds, after.vms, after.queues, after.jobs, after.binds, after.bos, base->vms, base->queues, base->jobs, base->binds, base->bos);
}

static void check_destroy(struct gpu *g, uint32_t q)
{
    struct destroy_arg v = { .id = g->vm };
    CHECK("gc_vm_destroy_busy_refused", DIO(g->fd, GC_VM_DESTROY, &v) != 0 && errno == EBUSY, "errno=%d", errno);
    struct destroy_arg qd = { .id = q };
    CHECK("gc_queue_destroy", DIO(g->fd, GC_QUEUE_DESTROY, &qd) == 0, "errno=%d", errno);
    CHECK("gc_queue_destroy_twice_refused", DIO(g->fd, GC_QUEUE_DESTROY, &qd) != 0 && errno == ENOENT, "errno=%d", errno);
}

int main(void)
{
    struct gpu g = { 0 };
    struct dev_query base = { 0 };
    int fd = open("/dev/dri/renderD128", O_RDWR);
    CHECKC("gc_open_render", fd >= 0, "errno=%d", errno);
    check_device(fd, &base);
    CHECK("gc_setup", gpu_open(&g) == 0, "errno=%d", errno);
    uint32_t q = queue_new(g.fd, g.vm);
    CHECK("gc_queue_create", q != 0, "errno=%d", errno);
    check_objects(&g);
    check_exec(&g, q);
    check_dependency(&g, q);
    check_fault(&g);
    check_timeout(&g);
    check_unbind(&g);
    check_prime(&g);
    check_close_reaps(fd);
    check_destroy(&g, q);
    printf("GCT_DONE\n");
    return 0;
}
