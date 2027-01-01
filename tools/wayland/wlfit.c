// SPDX-License-Identifier: GPL-2.0-only
// wlfit -- test client of tools/wayland/fit.sh: a toplevel whose first buffer is larger than the work area.
//   wlfit <socket> keep     like winewayland with a Vulkan child surface: answers the size request with empty commits
//   wlfit <socket> shrink   like GTK: attaches a buffer of the requested size
//   wlfit <socket> full     like a browser video: shrinks, goes fullscreen, comes back
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <wayland-client.h>
#include "xdg-shell-client-protocol.h"

#define START_W 1280
#define START_H 720
#define COLOUR 0xFF3264C8u
#define FRAMES 40
#define FRAME_MS 100

static struct wl_compositor *comp;
static struct wl_shm *shm;
static struct xdg_wm_base *wmbase;
static int asked_w, asked_h, configured, first_released, fullscreen;

static void b_release(void *d, struct wl_buffer *b) { if (d) first_released = 1; }
static const struct wl_buffer_listener buffer_events = { b_release };

static struct wl_buffer *make_buffer(int w, int h, int first)
{
    int size = w * h * 4, fd = syscall(SYS_memfd_create, "wlfit", 0);
    if (fd < 0 || ftruncate(fd, size) < 0)
        return NULL;
    uint32_t *px = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (px == MAP_FAILED)
        return NULL;
    for (int i = 0; i < w * h; i++)
        px[i] = COLOUR;
    struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, size);
    struct wl_buffer *buffer = wl_shm_pool_create_buffer(pool, 0, w, h, w * 4, WL_SHM_FORMAT_ARGB8888);
    wl_shm_pool_destroy(pool);
    wl_buffer_add_listener(buffer, &buffer_events, first ? &first_released : NULL);
    close(fd);
    return buffer;
}

static void t_configure(void *d, struct xdg_toplevel *t, int32_t w, int32_t h, struct wl_array *states)
{
    if (w > 0 && h > 0) {
        asked_w = w;
        asked_h = h;
    }
    fullscreen = 0;
    uint32_t *state;
    wl_array_for_each(state, states)
        fullscreen |= *state == XDG_TOPLEVEL_STATE_FULLSCREEN;
}
// Only reports: the window must survive the request, like an application that asks about unsaved work.
static void t_close(void *d, struct xdg_toplevel *t)
{
    static int times;
    printf("wlfit: close asked %d\n", ++times);
    fflush(stdout);
}
static const struct xdg_toplevel_listener toplevel_events = { t_configure, t_close };
static void x_configure(void *d, struct xdg_surface *x, uint32_t serial)
{
    configured = 1;
    xdg_surface_ack_configure(x, serial);
}
static const struct xdg_surface_listener xdg_events = { x_configure };
static void w_ping(void *d, struct xdg_wm_base *b, uint32_t serial) { xdg_wm_base_pong(b, serial); }
static const struct xdg_wm_base_listener base_events = { w_ping };

static void r_global(void *d, struct wl_registry *r, uint32_t id, const char *iface, uint32_t version)
{
    if (!strcmp(iface, wl_compositor_interface.name))
        comp = wl_registry_bind(r, id, &wl_compositor_interface, 4);
    else if (!strcmp(iface, wl_shm_interface.name))
        shm = wl_registry_bind(r, id, &wl_shm_interface, 1);
    else if (!strcmp(iface, xdg_wm_base_interface.name))
        wmbase = wl_registry_bind(r, id, &xdg_wm_base_interface, 1);
}
static void r_remove(void *d, struct wl_registry *r, uint32_t id) {}
static const struct wl_registry_listener registry_events = { r_global, r_remove };

static void show(struct wl_surface *s, struct wl_buffer *b, int w, int h)
{
    wl_surface_attach(s, b, 0, 0);
    wl_surface_damage_buffer(s, 0, 0, w, h);
    wl_surface_commit(s);
}

// Answers the configure events of a state change with buffers of the requested size, like a client that redraws itself.
static void follow_fullscreen(struct wl_display *dpy, struct wl_surface *surface, int wanted)
{
    struct timespec pause = { 0, FRAME_MS * 1000000L };
    int shown_w = 0, shown_h = 0;
    for (int i = 0; i < FRAMES && wl_display_roundtrip(dpy) >= 0; i++) {
        if (fullscreen == wanted && (asked_w != shown_w || asked_h != shown_h)) {
            shown_w = asked_w;
            shown_h = asked_h;
            show(surface, make_buffer(shown_w, shown_h, 0), shown_w, shown_h);
        }
        nanosleep(&pause, NULL);
    }
    printf("wlfit: fullscreen=%d size=%dx%d\n", fullscreen, asked_w, asked_h);
    fflush(stdout);
}

static void visit_fullscreen(struct wl_display *dpy, struct wl_surface *surface, struct xdg_toplevel *toplevel)
{
    printf("wlfit: before size=%dx%d\n", asked_w, asked_h);
    xdg_toplevel_set_fullscreen(toplevel, NULL);
    follow_fullscreen(dpy, surface, 1);
    xdg_toplevel_unset_fullscreen(toplevel);
    follow_fullscreen(dpy, surface, 0);
    printf("wlfit: full done\n");
    fflush(stdout);
}

int main(int argc, char **argv)
{
    const char *mode = argc > 2 ? argv[2] : "keep";
    int full = !strcmp(mode, "full"), shrink = full || !strcmp(mode, "shrink"), shrunk = 0;
    struct wl_display *dpy = wl_display_connect(argc > 1 ? argv[1] : "/tmp/wayland-0");
    if (!dpy)
        return 1;
    wl_registry_add_listener(wl_display_get_registry(dpy), &registry_events, NULL);
    wl_display_roundtrip(dpy);
    if (!comp || !shm || !wmbase)
        return 1;
    xdg_wm_base_add_listener(wmbase, &base_events, NULL);
    struct wl_surface *surface = wl_compositor_create_surface(comp);
    struct xdg_surface *xs = xdg_wm_base_get_xdg_surface(wmbase, surface);
    xdg_surface_add_listener(xs, &xdg_events, NULL);
    struct xdg_toplevel *toplevel = xdg_surface_get_toplevel(xs);
    xdg_toplevel_add_listener(toplevel, &toplevel_events, NULL);
    wl_surface_commit(surface);
    while (!configured && wl_display_dispatch(dpy) != -1)
        ;
    show(surface, make_buffer(START_W, START_H, 1), START_W, START_H);
    struct timespec pause = { 0, FRAME_MS * 1000000L };
    for (int i = 0; i < FRAMES; i++) {
        if (wl_display_roundtrip(dpy) < 0)
            return 1;
        if (shrink && !shrunk && asked_w && asked_w < START_W) {
            show(surface, make_buffer(asked_w, asked_h, 0), asked_w, asked_h);
            shrunk = 1;
        } else {
            wl_surface_commit(surface);
        }
        nanosleep(&pause, NULL);
    }
    printf("wlfit: %s asked=%dx%d released=%d\n", mode, asked_w, asked_h, first_released);
    fflush(stdout);
    if (full)
        visit_fullscreen(dpy, surface, toplevel);
    for (;;)
        if (wl_display_dispatch(dpy) == -1)
            return 0;
}
