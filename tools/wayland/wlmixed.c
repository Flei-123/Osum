// SPDX-License-Identifier: GPL-2.0-only
// wlmixed -- a window put together the way Firefox does it (test client of tools/wayland/mixed.sh):
//   toplevel    GTK3: drawn at the integer wl_output.scale, wl_surface.set_buffer_scale              FRAME_COLOUR
//   content     subsurface at MARGIN: drawn at the wp_fractional_scale, wp_viewport destination      one-pixel columns
//   stamp       subsurface at MARGIN: a one-pixel buffer stretched by its wp_viewport                STAMP_COLOUR
// It starts at 100 %, changes the system scale itself to argv[2] percent, waits for the new scales, then maximizes.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <poll.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <wayland-client.h>
#include "xdg-shell-client-protocol.h"
#include "viewporter-client-protocol.h"
#include "fractional-scale-v1-client-protocol.h"

#define SYS_OSUM_SCREEN 1805
#define SCREEN_HEAD_SCALE 12
#define START_W 300
#define START_H 200
#define MARGIN 20
#define STAMP_SIZE 40
#define FRAME_COLOUR 0xFFC83232u
#define STAMP_COLOUR 0xFF32A032u
#define COLUMN_DARK 0xFF101060u
#define COLUMN_LIGHT 0xFFF0F0A0u
#define FRACTION_ONE 120

struct layer {
    struct wl_surface *surface;
    struct wp_viewport *viewport;
};

static struct wl_display *dpy;
static struct wl_compositor *comp;
static struct wl_subcompositor *subcomp;
static struct wl_shm *shm;
static struct xdg_wm_base *wmbase;
static struct wp_viewporter *viewporter;
static struct wp_fractional_scale_manager_v1 *fractions;
static struct xdg_toplevel *toplevel;
static struct layer frame, content, stamp;
static int out_scale = 1, fraction = FRACTION_ONE;
static int width = START_W, height = START_H, maximized, configured, dirty;

static void say(const char *what)
{
    printf("wlmixed: %s logical=%dx%d out=%d fraction=%d max=%d\n", what, width, height, out_scale, fraction, maximized);
    fflush(stdout);
}

static uint32_t frame_pixel(int x) { return FRAME_COLOUR; }
static uint32_t stamp_pixel(int x) { return STAMP_COLOUR; }
static uint32_t column_pixel(int x) { return x % 2 ? COLUMN_LIGHT : COLUMN_DARK; }

static void show(struct layer *layer, int w, int h, uint32_t (*colour)(int))
{
    int stride = w * 4, size = stride * h, x, y;
    int fd = syscall(SYS_memfd_create, "wlmixed", 0);
    uint32_t *px;
    struct wl_shm_pool *pool;
    struct wl_buffer *buffer;
    if (fd < 0 || ftruncate(fd, size) < 0)
        exit(2);
    px = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (px == MAP_FAILED)
        exit(2);
    for (y = 0; y < h; y++)
        for (x = 0; x < w; x++)
            px[y * w + x] = colour(x);
    pool = wl_shm_create_pool(shm, fd, size);
    buffer = wl_shm_pool_create_buffer(pool, 0, w, h, stride, WL_SHM_FORMAT_XRGB8888);
    wl_shm_pool_destroy(pool);
    munmap(px, size);
    close(fd);
    wl_surface_attach(layer->surface, buffer, 0, 0);
    wl_surface_damage_buffer(layer->surface, 0, 0, INT32_MAX, INT32_MAX);
    wl_surface_commit(layer->surface);
}

static int device(int logical) { return (logical * fraction + FRACTION_ONE / 2) / FRACTION_ONE; }

static void draw(void)
{
    int w = width - 2 * MARGIN, h = height - 2 * MARGIN;
    wl_surface_set_buffer_scale(frame.surface, out_scale);
    show(&frame, width * out_scale, height * out_scale, frame_pixel);
    wp_viewport_set_destination(content.viewport, w, h);
    show(&content, device(w), device(h), column_pixel);
    wp_viewport_set_destination(stamp.viewport, STAMP_SIZE, STAMP_SIZE);
    show(&stamp, 1, 1, stamp_pixel);
    wl_display_roundtrip(dpy);
    say("drawn");
}

static void o_geometry(void *d, struct wl_output *o, int32_t x, int32_t y, int32_t pw, int32_t ph, int32_t sp, const char *mk, const char *md, int32_t t) {}
static void o_mode(void *d, struct wl_output *o, uint32_t f, int32_t w, int32_t h, int32_t r) {}
static void o_done(void *d, struct wl_output *o) {}
static void o_scale(void *d, struct wl_output *o, int32_t s)
{
    dirty |= out_scale != s;
    out_scale = s;
}
static const struct wl_output_listener output_events = { o_geometry, o_mode, o_done, o_scale };

static void f_preferred(void *d, struct wp_fractional_scale_v1 *f, uint32_t scale)
{
    dirty |= fraction != (int)scale;
    fraction = scale;
}
static const struct wp_fractional_scale_v1_listener fraction_events = { f_preferred };

static void t_configure(void *d, struct xdg_toplevel *t, int32_t w, int32_t h, struct wl_array *states)
{
    uint32_t *state;
    maximized = 0;
    wl_array_for_each(state, states)
        maximized |= *state == XDG_TOPLEVEL_STATE_MAXIMIZED;
    if (w <= 0 || h <= 0)
        return;
    dirty |= w != width || h != height;
    width = w;
    height = h;
}
static void t_close(void *d, struct xdg_toplevel *t) { exit(0); }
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
    else if (!strcmp(iface, wl_subcompositor_interface.name))
        subcomp = wl_registry_bind(r, id, &wl_subcompositor_interface, 1);
    else if (!strcmp(iface, wl_shm_interface.name))
        shm = wl_registry_bind(r, id, &wl_shm_interface, 1);
    else if (!strcmp(iface, xdg_wm_base_interface.name))
        wmbase = wl_registry_bind(r, id, &xdg_wm_base_interface, 1);
    else if (!strcmp(iface, wp_viewporter_interface.name))
        viewporter = wl_registry_bind(r, id, &wp_viewporter_interface, 1);
    else if (!strcmp(iface, wp_fractional_scale_manager_v1_interface.name))
        fractions = wl_registry_bind(r, id, &wp_fractional_scale_manager_v1_interface, 1);
    else if (!strcmp(iface, wl_output_interface.name))
        wl_output_add_listener(wl_registry_bind(r, id, &wl_output_interface, 2), &output_events, NULL);
}
static void r_remove(void *d, struct wl_registry *r, uint32_t id) {}
static const struct wl_registry_listener registry_events = { r_global, r_remove };

static void add_child(struct layer *layer)
{
    struct wl_subsurface *sub;
    layer->surface = wl_compositor_create_surface(comp);
    layer->viewport = wp_viewporter_get_viewport(viewporter, layer->surface);
    sub = wl_subcompositor_get_subsurface(subcomp, layer->surface, frame.surface);
    wl_subsurface_set_position(sub, MARGIN, MARGIN);
    wl_subsurface_set_desync(sub);
}

static void open_window(void)
{
    struct xdg_surface *xs;
    frame.surface = wl_compositor_create_surface(comp);
    xs = xdg_wm_base_get_xdg_surface(wmbase, frame.surface);
    xdg_surface_add_listener(xs, &xdg_events, NULL);
    toplevel = xdg_surface_get_toplevel(xs);
    xdg_toplevel_add_listener(toplevel, &toplevel_events, NULL);
    xdg_toplevel_set_title(toplevel, "wlmixed");
    wl_surface_commit(frame.surface);
    while (!configured && wl_display_dispatch(dpy) != -1)
        ;
    add_child(&content);
    add_child(&stamp);
    wp_fractional_scale_v1_add_listener(
        wp_fractional_scale_manager_v1_get_fractional_scale(fractions, content.surface), &fraction_events, NULL);
    wl_display_roundtrip(dpy);
    draw();
}

static long now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

static void run_for(long ms)
{
    long end = now_ms() + ms;
    while (now_ms() < end) {
        struct pollfd pfd = { wl_display_get_fd(dpy), POLLIN, 0 };
        while (wl_display_prepare_read(dpy) != 0)
            wl_display_dispatch_pending(dpy);
        wl_display_flush(dpy);
        if (poll(&pfd, 1, 50) > 0)
            wl_display_read_events(dpy);
        else
            wl_display_cancel_read(dpy);
        wl_display_dispatch_pending(dpy);
        if (dirty) {
            dirty = 0;
            draw();
        }
    }
}

int main(int argc, char **argv)
{
    int percent = argc > 2 ? atoi(argv[2]) : 150;
    dpy = wl_display_connect(argc > 1 ? argv[1] : "/tmp/wayland-0");
    if (!dpy)
        return 1;
    wl_registry_add_listener(wl_display_get_registry(dpy), &registry_events, NULL);
    wl_display_roundtrip(dpy);
    if (!comp || !subcomp || !shm || !wmbase || !viewporter || !fractions)
        return 1;
    xdg_wm_base_add_listener(wmbase, &base_events, NULL);
    wl_display_roundtrip(dpy);
    open_window();
    run_for(3000);
    printf("wlmixed: scale-set %d result=%ld\n", percent, syscall(SYS_OSUM_SCREEN, SCREEN_HEAD_SCALE, 0, percent));
    run_for(3000);
    say("rescaled");
    xdg_toplevel_set_maximized(toplevel);
    run_for(4000);
    say("settled");
    run_for(600000);
    return 0;
}
