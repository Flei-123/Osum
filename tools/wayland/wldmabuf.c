/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>
#include "xdg-shell-client-protocol.h"
#include "linux-dmabuf-unstable-v1-client-protocol.h"

#define IOWR(nr, sz) ((3u << 30) | ((unsigned)(sz) << 16) | (0x64u << 8) | (nr))
#define VG_MAP 0x41
#define VG_EXEC 0x42
#define VG_CREATE 0x44
#define PRIME_HANDLE_TO_FD 0x2d
#define NODE_PATH "/dev/dri/renderD128"
#define SIDE 96u
#define STRIDE (SIDE * 4u)
#define BYTES (STRIDE * SIDE)
#define FILL 0x11223344u
#define COLOR_MASK 0x00FFFFFFu
#define RED_RGB 0x00FF0000u
#define FLOAT_ONE 0x3F800000u
#define SURFACE 20u
#define RES_TARGET_2D 2u
#define RES_FORMAT_B8G8R8X8 2u
#define RES_BIND 0x14000Au
#define FORMAT_XRGB8888 0x34325258u
#define FORMAT_ARGB8888 0x34325241u
#define RENDER_DEVICE 0xE280u
#define TABLE_ENTRIES 2u
#define SETTLE_ROUNDS 6
#define SETTLE_MS 400

struct vg_create { uint32_t target, format, bind, width, height, depth, array_size, last_level, nr_samples, flags, bo_handle, res_handle, size, stride; };
struct vg_map { uint64_t offset; uint32_t handle, pad; };
struct vg_exec { uint32_t flags, size; uint64_t command, bo_handles; uint32_t num_bo, fence_fd, ring, stride, nin, nout; uint64_t in_sync, out_sync; };
struct prime_handle { uint32_t handle, flags; int32_t fd; };

static struct wl_display *dpy;
static struct wl_compositor *comp;
static struct xdg_wm_base *wmbase;
static struct zwp_linux_dmabuf_v1 *dmabuf;
static uint32_t dmabuf_version;
static int configured;
static int feedback_done;
static uint64_t feedback_device;
static unsigned table_entries, table_ok, tranche_formats, tranche_ok;

static void say(const char *fmt, ...)
{
    char line[300];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(line, sizeof line, fmt, ap);
    va_end(ap);
    printf("wldmabuf: %s\n", line);
    fflush(stdout);
}

static void fb_table(void *d, struct zwp_linux_dmabuf_feedback_v1 *f, int32_t fd, uint32_t size)
{
    const uint32_t *t = mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0);
    table_entries = size / 16;
    if (t != MAP_FAILED) {
        table_ok = table_entries == TABLE_ENTRIES && t[0] == FORMAT_ARGB8888 && t[1] == 0 && t[2] == 0 && t[3] == 0
            && t[4] == FORMAT_XRGB8888 && t[5] == 0 && t[6] == 0 && t[7] == 0;
        munmap((void *)t, size);
    }
    close(fd);
}

static void fb_main(void *d, struct zwp_linux_dmabuf_feedback_v1 *f, struct wl_array *dev)
{
    if (dev->size == sizeof feedback_device) memcpy(&feedback_device, dev->data, sizeof feedback_device);
}

static void fb_target(void *d, struct zwp_linux_dmabuf_feedback_v1 *f, struct wl_array *dev) {}
static void fb_flags(void *d, struct zwp_linux_dmabuf_feedback_v1 *f, uint32_t flags) {}

static void fb_formats(void *d, struct zwp_linux_dmabuf_feedback_v1 *f, struct wl_array *idx)
{
    const uint16_t *p = idx->data;
    tranche_formats = idx->size / 2;
    tranche_ok = tranche_formats == TABLE_ENTRIES && p[0] == 0 && p[1] == 1;
}

static void fb_tranche_done(void *d, struct zwp_linux_dmabuf_feedback_v1 *f) {}
static void fb_done(void *d, struct zwp_linux_dmabuf_feedback_v1 *f) { feedback_done = 1; }

static const struct zwp_linux_dmabuf_feedback_v1_listener fb_l = { fb_done, fb_table, fb_main, fb_tranche_done, fb_target, fb_formats, fb_flags };

static void reg_global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t ver)
{
    if (!strcmp(iface, "wl_compositor")) comp = wl_registry_bind(r, name, &wl_compositor_interface, ver < 4 ? ver : 4);
    else if (!strcmp(iface, "xdg_wm_base")) wmbase = wl_registry_bind(r, name, &xdg_wm_base_interface, 1);
    else if (!strcmp(iface, "zwp_linux_dmabuf_v1")) {
        dmabuf_version = ver < 4 ? ver : 4;
        dmabuf = wl_registry_bind(r, name, &zwp_linux_dmabuf_v1_interface, dmabuf_version);
    }
}

static void reg_remove(void *d, struct wl_registry *r, uint32_t name) {}
static const struct wl_registry_listener reg_l = { reg_global, reg_remove };

static void ping(void *d, struct xdg_wm_base *w, uint32_t serial) { xdg_wm_base_pong(w, serial); }
static const struct xdg_wm_base_listener wm_l = { ping };

static void xs_conf(void *d, struct xdg_surface *xs, uint32_t serial)
{
    xdg_surface_ack_configure(xs, serial);
    configured = 1;
}

static const struct xdg_surface_listener xs_l = { xs_conf };
static void tl_conf(void *d, struct xdg_toplevel *t, int32_t w, int32_t h, struct wl_array *s) {}
static void tl_close(void *d, struct xdg_toplevel *t) {}
static const struct xdg_toplevel_listener tl_l = { tl_conf, tl_close };

static int vio(int fd, unsigned nr, void *p, size_t sz) { return ioctl(fd, IOWR(nr, sz), p); }
#define VIO(fd, nr, p) vio(fd, nr, p, sizeof *(p))

static int render_red(int fd, uint32_t *bo, uint32_t **backing)
{
    struct vg_create c = { .target = RES_TARGET_2D, .format = RES_FORMAT_B8G8R8X8, .bind = RES_BIND, .width = SIDE, .height = SIDE,
                           .depth = 1, .array_size = 1, .size = BYTES, .stride = STRIDE };
    if (VIO(fd, VG_CREATE, &c)) return -1;
    struct vg_map m = { .handle = c.bo_handle };
    if (VIO(fd, VG_MAP, &m)) return -2;
    *backing = mmap(NULL, BYTES, PROT_READ | PROT_WRITE, MAP_SHARED, fd, (off_t)m.offset);
    if (*backing == MAP_FAILED) return -3;
    uint32_t s[] = { 0x00050801, SURFACE, c.res_handle, RES_FORMAT_B8G8R8X8, 0, 0, 0x00030005, 1, 0, SURFACE,
                     0x00080007, 4, FLOAT_ONE, 0, 0, FLOAT_ONE, 0, 0, 0 };
    struct vg_exec e = { .size = sizeof s, .command = (uintptr_t)s, .bo_handles = (uintptr_t)&c.bo_handle, .num_bo = 1 };
    if (VIO(fd, VG_EXEC, &e)) return -4;
    for (unsigned i = 0; i < SIDE * SIDE; i++) (*backing)[i] = FILL;
    *bo = c.bo_handle;
    return 0;
}

static int export_fd(int fd, uint32_t bo)
{
    struct prime_handle p = { .handle = bo, .flags = O_CLOEXEC, .fd = -1 };
    if (vio(fd, PRIME_HANDLE_TO_FD, &p, sizeof p)) return -1;
    return p.fd;
}

static void settle(void)
{
    for (int i = 0; i < SETTLE_ROUNDS; i++) {
        wl_display_roundtrip(dpy);
        poll(NULL, 0, SETTLE_MS);
    }
}

static int check_feedback(void)
{
    struct zwp_linux_dmabuf_feedback_v1 *fb = zwp_linux_dmabuf_v1_get_default_feedback(dmabuf);
    zwp_linux_dmabuf_feedback_v1_add_listener(fb, &fb_l, NULL);
    wl_display_roundtrip(dpy);
    int ok = feedback_done && feedback_device == RENDER_DEVICE && table_ok && tranche_ok;
    say("feedback %s device=0x%llx table_entries=%u table_ok=%d tranche_formats=%u tranche_ok=%d", ok ? "ok" : "BAD",
        (unsigned long long)feedback_device, table_entries, table_ok, tranche_formats, tranche_ok);
    zwp_linux_dmabuf_feedback_v1_destroy(fb);
    return ok;
}

static int show_buffer(struct wl_surface *surf, int prime)
{
    struct zwp_linux_buffer_params_v1 *params = zwp_linux_dmabuf_v1_create_params(dmabuf);
    zwp_linux_buffer_params_v1_add(params, prime, 0, 0, STRIDE, 0, 0);
    struct wl_buffer *buf = zwp_linux_buffer_params_v1_create_immed(params, SIDE, SIDE, FORMAT_XRGB8888, 0);
    zwp_linux_buffer_params_v1_destroy(params);
    wl_display_roundtrip(dpy);
    if (wl_display_get_error(dpy)) {
        say("buffer import FAILED protocol error %d", wl_display_get_error(dpy));
        return 0;
    }
    wl_surface_attach(surf, buf, 0, 0);
    wl_surface_damage_buffer(surf, 0, 0, SIDE, SIDE);
    wl_surface_commit(surf);
    settle();
    return 1;
}

int main(int argc, char **argv)
{
    const char *sock = argc > 1 ? argv[1] : "/tmp/wayland-0";
    dpy = wl_display_connect(sock);
    if (!dpy) {
        say("connect failed");
        return 1;
    }
    struct wl_registry *reg = wl_display_get_registry(dpy);
    wl_registry_add_listener(reg, &reg_l, NULL);
    wl_display_roundtrip(dpy);
    if (!comp || !wmbase) {
        say("compositor or xdg_wm_base missing");
        return 1;
    }
    if (!dmabuf) {
        say("dmabuf absent: the global is not offered, a client has to use wl_shm");
        return 3;
    }
    say("dmabuf global bound version=%u", dmabuf_version);
    xdg_wm_base_add_listener(wmbase, &wm_l, NULL);
    int fb_ok = dmabuf_version >= 4 ? check_feedback() : 0;
    int node = open(NODE_PATH, O_RDWR | O_CLOEXEC);
    uint32_t bo = 0, *backing = NULL;
    int rr = node < 0 ? -9 : render_red(node, &bo, &backing);
    say("render node fd=%d errno=%d gpu_clear=%d first_pixel_before=0x%08x", node, node < 0 ? errno : 0, rr, rr == 0 ? backing[0] : 0);
    int prime = rr == 0 ? export_fd(node, bo) : -1;
    say("prime export fd=%d", prime);
    struct wl_surface *surf = wl_compositor_create_surface(comp);
    struct xdg_surface *xs = xdg_wm_base_get_xdg_surface(wmbase, surf);
    xdg_surface_add_listener(xs, &xs_l, NULL);
    struct xdg_toplevel *tl = xdg_surface_get_toplevel(xs);
    xdg_toplevel_add_listener(tl, &tl_l, NULL);
    xdg_toplevel_set_title(tl, "wldmabuf");
    wl_surface_commit(surf);
    for (int i = 0; i < 20 && !configured; i++) wl_display_roundtrip(dpy);
    if (prime >= 0 && show_buffer(surf, prime)) {
        uint32_t after = backing[SIDE * SIDE / 2 + SIDE / 2];
        say("committed first_pixel_after=0x%08x pulled=%s red=%s", after, after != FILL ? "yes" : "no",
            (after & COLOR_MASK) == RED_RGB ? "yes" : "no");
    } else {
        say("no GPU buffer shown");
    }
    say("done fb_ok=%d", fb_ok);
    for (int i = 0; i < 600; i++) {
        wl_display_roundtrip(dpy);
        poll(NULL, 0, 1000);
    }
    return 0;
}
