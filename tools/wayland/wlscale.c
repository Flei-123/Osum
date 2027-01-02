// SPDX-License-Identifier: GPL-2.0-only
// Test client for tools/wayland/scale.sh: behaves like a HiDPI-aware GTK app. It reads wl_output.scale, draws a window with a
// header of two "tabs" at that scale (buffer = logical size x scale, wl_surface.set_buffer_scale) and reports what wayd tells it.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <stdio.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <time.h>
#include <poll.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <wayland-client.h>
#include "xdg-shell-client-protocol.h"

#define LOGICAL_W 240
#define LOGICAL_H 120
#define HEADER_H 30
#define TAB_W 100
#define TAB1_COLOUR 0xFFC83232u
#define TAB2_COLOUR 0xFF3232C8u
#define HEADER_REST_COLOUR 0xFF202020u
#define BODY_COLOUR 0xFFF2F2F2u
#define MAXIMIZE_DEFAULT_MS 800L

static const char *name = "?";
static struct wl_display *dpy;
static struct wl_compositor *comp;
static struct wl_shm *shm;
static struct xdg_wm_base *wmbase;
static struct wl_seat *seat;
static struct wl_surface *surface;
static struct xdg_toplevel *toplevel;
static int out_scale = 1;
static int entered;
static int configured;
static int ptr_x, ptr_y;

static void say(const char *fmt, ...)
{
    char line[300];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(line, sizeof line, fmt, ap);
    va_end(ap);
    printf("wlscale[%s]: %s\n", name, line);
    fflush(stdout);
}

static long now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

static void pump_ms(long ms)
{
    long end = now_ms() + ms;
    while (now_ms() < end) {
        struct pollfd pfd;
        while (wl_display_prepare_read(dpy) != 0)
            wl_display_dispatch_pending(dpy);
        wl_display_flush(dpy);
        pfd.fd = wl_display_get_fd(dpy);
        pfd.events = POLLIN;
        if (poll(&pfd, 1, 20) > 0)
            wl_display_read_events(dpy);
        else
            wl_display_cancel_read(dpy);
        wl_display_dispatch_pending(dpy);
    }
}

static void o_geometry(void *d, struct wl_output *o, int32_t x, int32_t y, int32_t pw, int32_t ph, int32_t sp, const char *mk, const char *md, int32_t t) {}
static void o_mode(void *d, struct wl_output *o, uint32_t f, int32_t w, int32_t h, int32_t r) {}
static void o_done(void *d, struct wl_output *o) {}
static void o_scale(void *d, struct wl_output *o, int32_t s) { out_scale = s; }
static const struct wl_output_listener o_l = { o_geometry, o_mode, o_done, o_scale };

static void s_enter(void *d, struct wl_surface *s, struct wl_output *o) { entered = 1; }
static void s_leave(void *d, struct wl_surface *s, struct wl_output *o) { entered = 0; }
static const struct wl_surface_listener s_l = { s_enter, s_leave };

static int tab_at(int x, int y)
{
    if (y < 0 || y >= HEADER_H)
        return 0;
    if (x < TAB_W)
        return 1;
    if (x < 2 * TAB_W)
        return 2;
    return 0;
}

static void p_enter(void *d, struct wl_pointer *p, uint32_t s, struct wl_surface *sf, wl_fixed_t x, wl_fixed_t y)
{
    ptr_x = wl_fixed_to_int(x);
    ptr_y = wl_fixed_to_int(y);
    say("ptr enter x=%d y=%d", ptr_x, ptr_y);
}
static void p_leave(void *d, struct wl_pointer *p, uint32_t s, struct wl_surface *sf) {}
static void p_motion(void *d, struct wl_pointer *p, uint32_t t, wl_fixed_t x, wl_fixed_t y)
{
    ptr_x = wl_fixed_to_int(x);
    ptr_y = wl_fixed_to_int(y);
}
static void p_button(void *d, struct wl_pointer *p, uint32_t s, uint32_t t, uint32_t b, uint32_t st)
{
    if (st == WL_POINTER_BUTTON_STATE_PRESSED)
        say("button x=%d y=%d tab=%d", ptr_x, ptr_y, tab_at(ptr_x, ptr_y));
}
static void p_axis(void *d, struct wl_pointer *p, uint32_t t, uint32_t a, wl_fixed_t v) {}
static void p_frame(void *d, struct wl_pointer *p) {}
static void p_axis_source(void *d, struct wl_pointer *p, uint32_t s) {}
static void p_axis_stop(void *d, struct wl_pointer *p, uint32_t t, uint32_t a) {}
static void p_axis_discrete(void *d, struct wl_pointer *p, uint32_t a, int32_t v) {}
static const struct wl_pointer_listener p_l = { p_enter, p_leave, p_motion, p_button, p_axis, p_frame, p_axis_source, p_axis_stop, p_axis_discrete };

static void seat_caps(void *d, struct wl_seat *s, uint32_t caps)
{
    if (caps & WL_SEAT_CAPABILITY_POINTER)
        wl_pointer_add_listener(wl_seat_get_pointer(s), &p_l, NULL);
}
static void seat_name(void *d, struct wl_seat *s, const char *n) {}
static const struct wl_seat_listener seat_l = { seat_caps, seat_name };

static void reg_global(void *d, struct wl_registry *r, uint32_t n, const char *iface, uint32_t v)
{
    if (!strcmp(iface, "wl_compositor"))
        comp = wl_registry_bind(r, n, &wl_compositor_interface, v < 4 ? v : 4);
    else if (!strcmp(iface, "wl_shm"))
        shm = wl_registry_bind(r, n, &wl_shm_interface, 1);
    else if (!strcmp(iface, "xdg_wm_base"))
        wmbase = wl_registry_bind(r, n, &xdg_wm_base_interface, 3);
    else if (!strcmp(iface, "wl_output"))
        wl_output_add_listener(wl_registry_bind(r, n, &wl_output_interface, v < 2 ? v : 2), &o_l, NULL);
    else if (!strcmp(iface, "wl_seat")) {
        seat = wl_registry_bind(r, n, &wl_seat_interface, v < 5 ? v : 5);
        wl_seat_add_listener(seat, &seat_l, NULL);
    }
}
static void reg_remove(void *d, struct wl_registry *r, uint32_t n) {}
static const struct wl_registry_listener reg_l = { reg_global, reg_remove };

static void ping(void *d, struct xdg_wm_base *b, uint32_t serial) { xdg_wm_base_pong(b, serial); }
static const struct xdg_wm_base_listener wm_l = { ping };

static void xs_configure(void *d, struct xdg_surface *xs, uint32_t serial)
{
    xdg_surface_ack_configure(xs, serial);
    configured = 1;
}
static const struct xdg_surface_listener xs_l = { xs_configure };

static void tl_configure(void *d, struct xdg_toplevel *t, int32_t w, int32_t h, struct wl_array *s)
{
    // The window is also told its size when it becomes active; the gate has to tell that from the maximize answer.
    int maximized = 0;
    uint32_t *state;
    wl_array_for_each(state, s)
        if (*state == XDG_TOPLEVEL_STATE_MAXIMIZED)
            maximized = 1;
    if (w > 0 && h > 0)
        say("configure w=%d h=%d maximized=%d", w, h, maximized);
}
static void tl_close(void *d, struct xdg_toplevel *t) {}
static const struct xdg_toplevel_listener tl_l = { tl_configure, tl_close };

static uint32_t pixel_at(int x, int y)
{
    if (y >= HEADER_H * out_scale)
        return BODY_COLOUR;
    if (x < TAB_W * out_scale)
        return TAB1_COLOUR;
    if (x < 2 * TAB_W * out_scale)
        return TAB2_COLOUR;
    return HEADER_REST_COLOUR;
}

static struct wl_buffer *draw_window(int bw, int bh)
{
    int stride = bw * 4, size = stride * bh, x, y;
    int fd = syscall(SYS_memfd_create, "wlscale", 0);
    uint32_t *px;
    struct wl_shm_pool *pool;
    struct wl_buffer *b;
    if (fd < 0 || ftruncate(fd, size) < 0)
        return NULL;
    px = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (px == MAP_FAILED)
        return NULL;
    for (y = 0; y < bh; y++)
        for (x = 0; x < bw; x++)
            px[y * bw + x] = pixel_at(x, y);
    pool = wl_shm_create_pool(shm, fd, size);
    b = wl_shm_pool_create_buffer(pool, 0, bw, bh, stride, WL_SHM_FORMAT_XRGB8888);
    wl_shm_pool_destroy(pool);
    close(fd);
    return b;
}

static int open_window(void)
{
    struct xdg_surface *xs;
    struct wl_buffer *b;
    int bw = LOGICAL_W * out_scale, bh = LOGICAL_H * out_scale;
    surface = wl_compositor_create_surface(comp);
    wl_surface_add_listener(surface, &s_l, NULL);
    xs = xdg_wm_base_get_xdg_surface(wmbase, surface);
    xdg_surface_add_listener(xs, &xs_l, NULL);
    toplevel = xdg_surface_get_toplevel(xs);
    xdg_toplevel_add_listener(toplevel, &tl_l, NULL);
    xdg_toplevel_set_title(toplevel, name);
    wl_surface_commit(surface);
    while (!configured && wl_display_dispatch(dpy) != -1)
        ;
    b = draw_window(bw, bh);
    if (!b)
        return 0;
    wl_surface_set_buffer_scale(surface, out_scale);
    wl_surface_attach(surface, b, 0, 0);
    wl_surface_damage(surface, 0, 0, LOGICAL_W, LOGICAL_H);
    wl_surface_commit(surface);
    wl_display_roundtrip(dpy);
    say("window up logical=%dx%d buffer=%dx%d scale=%d", LOGICAL_W, LOGICAL_H, bw, bh, out_scale);
    return 1;
}

int main(int argc, char **argv)
{
    const char *sock = argc > 1 ? argv[1] : "/tmp/wayland-0";
    int secs = argc > 2 ? atoi(argv[2]) : 60;
    int maximize = argc > 4 && !strcmp(argv[4], "maximize");
    long maximize_ms = argc > 5 ? atol(argv[5]) : MAXIMIZE_DEFAULT_MS;
    long end;

    if (argc > 3)
        name = argv[3];
    dpy = wl_display_connect(sock);
    if (!dpy) {
        say("no display");
        return 1;
    }
    wl_registry_add_listener(wl_display_get_registry(dpy), &reg_l, NULL);
    wl_display_roundtrip(dpy);
    if (!comp || !shm || !wmbase || !seat) {
        say("globals missing");
        return 1;
    }
    xdg_wm_base_add_listener(wmbase, &wm_l, NULL);
    wl_display_roundtrip(dpy);
    if (!open_window()) {
        say("no buffer");
        return 1;
    }
    say("output scale=%d entered=%d", out_scale, entered);
    if (maximize) {
        pump_ms(maximize_ms);
        xdg_toplevel_set_maximized(toplevel);
    }
    end = now_ms() + secs * 1000L;
    while (now_ms() < end)
        pump_ms(100);
    say("end");
    wl_display_disconnect(dpy);
    return 0;
}
