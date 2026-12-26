/* SPDX-License-Identifier: GPL-2.0-only
 * Client of the gate wayfence: shows dma-bufs whose rendering ends late (a fence of the fake render driver lkpi-fakeuapi) and
 * measures when wayd answers the frame callback, and how long a second client waits for its answers meanwhile. */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include "xdg-shell-client-protocol.h"
#include "linux-dmabuf-unstable-v1-client-protocol.h"
#include "../../compat/linuxkpi/gembridge/qemu/fakeuapi.h"

#define NODE_PATH "/dev/dri/renderD128"
#define IOWR(type, nr, arg) ((3u << 30) | ((unsigned)sizeof(arg) << 16) | ((unsigned)(type) << 8) | (nr))
#define IOW(type, nr, arg) ((1u << 30) | ((unsigned)sizeof(arg) << 16) | ((unsigned)(type) << 8) | (nr))
#define DRM(fd, nr, arg) ioctl(fd, IOWR('d', nr, arg), &(arg))
#define DRIVER(fd, nr, arg) DRM(fd, 0x40u + (nr), arg)
#define NR_PRIME_TO_FD 0x2D
#define NR_SYNCOBJ_CREATE 0xBF
#define NR_SYNCOBJ_TO_FD 0xC1
#define NR_DMABUF_IMPORT_SYNC_FILE 3
#define EXPORT_SYNC_FILE 1u
#define SYNC_WRITE 2u
#define FORMAT_XRGB8888 0x34325258u
#define SIDE 96u
#define STRIDE (SIDE * 4u)
#define NO_FENCE 0u
#define LATE_MS 60u
#define NEVER_MS 20000u /* far beyond what wayd waits for a frame */
#define GIVE_UP_MS 3000u
#define US_PER_MS 1000u

struct prime { uint32_t handle, flags; int32_t fd; };
struct syncobj_create { uint32_t handle, flags; };
struct syncobj_fd { uint32_t handle, flags; int32_t fd; uint32_t pad; uint64_t point; };
struct sync_file_arg { uint32_t flags; int32_t fd; };

/* One connection with the globals it needs. */
struct client {
    struct wl_display *dpy;
    struct wl_compositor *comp;
    struct xdg_wm_base *wmbase;
    struct zwp_linux_dmabuf_v1 *dmabuf;
    struct wl_surface *surface;
    int configured;
};

static uint64_t now_us(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec * 1000000u + (uint64_t)t.tv_nsec / 1000u;
}

static void reg_global(void *data, struct wl_registry *r, uint32_t name, const char *iface, uint32_t version)
{
    struct client *c = data;
    if (!strcmp(iface, "wl_compositor")) c->comp = wl_registry_bind(r, name, &wl_compositor_interface, version < 4 ? version : 4);
    else if (!strcmp(iface, "xdg_wm_base")) c->wmbase = wl_registry_bind(r, name, &xdg_wm_base_interface, 1);
    else if (!strcmp(iface, "zwp_linux_dmabuf_v1")) c->dmabuf = wl_registry_bind(r, name, &zwp_linux_dmabuf_v1_interface, 3);
}

static void reg_remove(void *data, struct wl_registry *r, uint32_t name) {}
static const struct wl_registry_listener reg_l = { reg_global, reg_remove };
static void ping(void *data, struct xdg_wm_base *w, uint32_t serial) { xdg_wm_base_pong(w, serial); }
static const struct xdg_wm_base_listener wm_l = { ping };

static void on_configure(void *data, struct xdg_surface *xs, uint32_t serial)
{
    xdg_surface_ack_configure(xs, serial);
    ((struct client *)data)->configured = 1;
}

static const struct xdg_surface_listener xs_l = { on_configure };
static void tl_conf(void *data, struct xdg_toplevel *t, int32_t w, int32_t h, struct wl_array *s) {}
static void tl_close(void *data, struct xdg_toplevel *t) {}
static const struct xdg_toplevel_listener tl_l = { tl_conf, tl_close };
static void on_frame(void *data, struct wl_callback *cb, uint32_t time) { *(int *)data = 1; }
static const struct wl_callback_listener frame_l = { on_frame };

static int connect_client(struct client *c, const char *sock)
{
    c->dpy = wl_display_connect(sock);
    if (!c->dpy) return 0;
    wl_registry_add_listener(wl_display_get_registry(c->dpy), &reg_l, c);
    wl_display_roundtrip(c->dpy);
    return c->comp && c->wmbase && c->dmabuf;
}

static int open_window(struct client *c)
{
    xdg_wm_base_add_listener(c->wmbase, &wm_l, NULL);
    c->surface = wl_compositor_create_surface(c->comp);
    struct xdg_surface *xs = xdg_wm_base_get_xdg_surface(c->wmbase, c->surface);
    xdg_surface_add_listener(xs, &xs_l, c);
    struct xdg_toplevel *tl = xdg_surface_get_toplevel(xs);
    xdg_toplevel_add_listener(tl, &tl_l, NULL);
    xdg_toplevel_set_title(tl, "wlfence");
    wl_surface_commit(c->surface);
    for (int i = 0; i < 20 && !c->configured; i++) wl_display_roundtrip(c->dpy);
    return c->configured;
}

static int new_dmabuf(int node)
{
    struct fakegc_gem_create bo = { .size = STRIDE * SIDE, .kind = FAKEGC_BO_PAGES };
    if (DRIVER(node, FAKEGC_NR_GEM_CREATE, bo)) return -1;
    struct prime p = { .handle = bo.handle, .flags = O_CLOEXEC | O_RDWR, .fd = -1 };
    return DRM(node, NR_PRIME_TO_FD, p) ? -1 : p.fd;
}

/* The buffer counts as being rendered for delay_ms, as after a submission to a real GPU. */
static int render_for(int node, int dmabuf, unsigned delay_ms)
{
    struct syncobj_create so = { 0 };
    if (DRM(node, NR_SYNCOBJ_CREATE, so)) return 0;
    struct fakegc_fence_args late = { .syncobj = so.handle, .delay_ms = delay_ms };
    if (DRIVER(node, FAKEGC_NR_FENCE, late)) return 0;
    struct syncobj_fd out = { .handle = so.handle, .flags = EXPORT_SYNC_FILE, .fd = -1 };
    if (DRM(node, NR_SYNCOBJ_TO_FD, out)) return 0;
    struct sync_file_arg in = { .flags = SYNC_WRITE, .fd = out.fd };
    int rc = ioctl(dmabuf, IOW('b', NR_DMABUF_IMPORT_SYNC_FILE, in), &in);
    close(out.fd);
    return rc == 0;
}

static struct wl_buffer *wrap(struct client *c, int dmabuf)
{
    struct zwp_linux_buffer_params_v1 *params = zwp_linux_dmabuf_v1_create_params(c->dmabuf);
    zwp_linux_buffer_params_v1_add(params, dmabuf, 0, 0, STRIDE, 0, 0);
    struct wl_buffer *buf = zwp_linux_buffer_params_v1_create_immed(params, SIDE, SIDE, FORMAT_XRGB8888, 0);
    zwp_linux_buffer_params_v1_destroy(params);
    wl_display_roundtrip(c->dpy);
    return buf;
}

static int rendered(int dmabuf)
{
    struct pollfd p = { .fd = dmabuf, .events = POLLIN };
    return poll(&p, 1, 0) == 1;
}

static void read_events(struct client *c)
{
    struct pollfd p = { .fd = wl_display_get_fd(c->dpy), .events = POLLIN };
    while (wl_display_prepare_read(c->dpy)) {
        if (wl_display_dispatch_pending(c->dpy) < 0) return;
    }
    wl_display_flush(c->dpy);
    if (poll(&p, 1, 1) > 0) wl_display_read_events(c->dpy);
    else wl_display_cancel_read(c->dpy);
    wl_display_dispatch_pending(c->dpy);
}

/* Shows a new buffer; prints when its frame callback came, whether the rendering was done by then, and the slowest roundtrip of the other client until then. */
static void show(const char *name, struct client *c, struct client *other, int node, unsigned delay_ms)
{
    int dmabuf = new_dmabuf(node), done = 0;
    struct wl_buffer *buf = dmabuf < 0 ? NULL : wrap(c, dmabuf);
    uint64_t start = now_us(), slowest = 0;
    int armed = buf && (delay_ms == NO_FENCE || render_for(node, dmabuf, delay_ms));
    if (!armed) {
        printf("wlfence: %s setup FAILED dmabuf=%d errno=%d\n", name, dmabuf, errno);
        return;
    }
    wl_callback_add_listener(wl_surface_frame(c->surface), &frame_l, &done);
    wl_surface_attach(c->surface, buf, 0, 0);
    wl_surface_damage_buffer(c->surface, 0, 0, SIDE, SIDE);
    wl_surface_commit(c->surface);
    wl_display_flush(c->dpy);
    while (!done && !wl_display_get_error(c->dpy) && now_us() - start < GIVE_UP_MS * US_PER_MS) {
        uint64_t asked = now_us();
        wl_display_roundtrip(other->dpy);
        uint64_t took = now_us() - asked;
        if (took > slowest) slowest = took;
        read_events(c);
    }
    unsigned shown_ms = (unsigned)((now_us() - start) / US_PER_MS);
    printf("wlfence: %s done=%d rendered=%d frame_ms=%u other_ms=%u error=%d\n", name, done, rendered(dmabuf), shown_ms,
           (unsigned)(slowest / US_PER_MS), wl_display_get_error(c->dpy));
    close(dmabuf);
}

int main(int argc, char **argv)
{
    static struct client window, other;
    const char *sock = argc > 1 ? argv[1] : "/tmp/wayland-0";
    setvbuf(stdout, NULL, _IOLBF, 0);
    int node = open(NODE_PATH, O_RDWR | O_CLOEXEC);
    if (node < 0 || !connect_client(&window, sock) || !connect_client(&other, sock) || !open_window(&window)) {
        printf("wlfence: setup FAILED node=%d errno=%d\n", node, errno);
        return 1;
    }
    show("first", &window, &other, node, NO_FENCE);
    show("ready", &window, &other, node, NO_FENCE);
    show("late", &window, &other, node, LATE_MS);
    show("again", &window, &other, node, NO_FENCE);
    show("hung", &window, &other, node, NEVER_MS);
    return 0;
}
