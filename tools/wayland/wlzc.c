// SPDX-License-Identifier: GPL-2.0-only
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <time.h>
#include <poll.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <wayland-client.h>
#include "xdg-shell-client-protocol.h"


#ifndef WIDTH
#define WIDTH 400
#define HEIGHT 300
#endif
#define CORNER_RADIUS 12
#define PHASE_FRAMES 100
#define PACED_FRAMES 60
#define SCATTER_SIZE 16
#define SMALL_SIZE 32
#define HIDDEN_WAIT_MS 1500
#define PROC_FRAMES "/proc/frames"

static struct wl_compositor *comp;
static struct wl_shm *shm;
static struct xdg_wm_base *wmbase;
static struct wl_display *dpy;
static struct wl_surface *surf;
static int configured;
static uint32_t *px;
static struct wl_buffer *buf;
static struct xdg_toplevel *tl;
static int frame_cbs;
static struct wl_subcompositor *subcomp;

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


static void say(const char *what, long v)
{
    printf("wlzc: %s=%ld\n", what, v);
    fflush(stdout);
}

/* Prints the kernel counters (frames.blit.*, frames.comp.*) so the gate can subtract two snapshots per phase. */
static void snap(const char *label)
{
    char line[160];
    FILE *f = fopen(PROC_FRAMES, "r");
    if (!f) {
        printf("wlzc: %s no-proc-frames\n", label);
        return;
    }
    while (fgets(line, sizeof line, f))
        if (!strncmp(line, "frames.blit.", 12) || !strncmp(line, "frames.comp.", 12))
            printf("wlzc: %s %s", label, line);
    fclose(f);
    fflush(stdout);
}

static void reg_global(void *d, struct wl_registry *r, uint32_t n, const char *iface, uint32_t v)
{
    if (!strcmp(iface, "wl_compositor"))
        comp = wl_registry_bind(r, n, &wl_compositor_interface, 1);
    else if (!strcmp(iface, "wl_shm"))
        shm = wl_registry_bind(r, n, &wl_shm_interface, 1);
    else if (!strcmp(iface, "xdg_wm_base"))
        wmbase = wl_registry_bind(r, n, &xdg_wm_base_interface, 3);
    else if (!strcmp(iface, "wl_subcompositor"))
        subcomp = wl_registry_bind(r, n, &wl_subcompositor_interface, 1);
}
static void reg_remove(void *d, struct wl_registry *r, uint32_t n) {}
static const struct wl_registry_listener reg_l = { reg_global, reg_remove };

static void ping(void *d, struct xdg_wm_base *b, uint32_t serial) { xdg_wm_base_pong(b, serial); }
static const struct xdg_wm_base_listener wm_l = { ping };

static void xs_conf(void *d, struct xdg_surface *xs, uint32_t serial)
{
    xdg_surface_ack_configure(xs, serial);
    configured = 1;
}
static const struct xdg_surface_listener xs_l = { xs_conf };

static void tl_configure(void *d, struct xdg_toplevel *t, int32_t w, int32_t h, struct wl_array *s) {}
static void tl_close(void *d, struct xdg_toplevel *t) {}
static const struct xdg_toplevel_listener tl_l = { tl_configure, tl_close };


static void frame_done(void *d, struct wl_callback *cb, uint32_t time)
{
    frame_cbs++;
    wl_callback_destroy(cb);
}
static const struct wl_callback_listener frame_l = { frame_done };

static struct wl_buffer *shm_buffer(uint32_t format, uint32_t **pixels)
{
    int stride = WIDTH * 4, size = stride * HEIGHT;
    int fd = syscall(SYS_memfd_create, "wlzc", 0);
    struct wl_shm_pool *pool;
    struct wl_buffer *made;
    if (fd < 0 || ftruncate(fd, size) < 0)
        return NULL;
    *pixels = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (*pixels == MAP_FAILED)
        return NULL;
    pool = wl_shm_create_pool(shm, fd, size);
    made = wl_shm_pool_create_buffer(pool, 0, WIDTH, HEIGHT, stride, format);
    wl_shm_pool_destroy(pool);
    close(fd);
    return made;
}


static void damage(int x, int y, int w, int h)
{
    wl_surface_damage_buffer(surf, x, y, w, h);
}

static void commit_with(int kind, int i)
{
    wl_surface_attach(surf, buf, 0, 0);
    if (kind == 0) {
        damage(0, 0, WIDTH, HEIGHT);
    } else if (kind == 1) {
        damage((i * 7) % (WIDTH - SMALL_SIZE), (i * 5) % (HEIGHT - SMALL_SIZE), SMALL_SIZE, SMALL_SIZE);
    } else {
        damage(0, 0, SCATTER_SIZE, SCATTER_SIZE);
        damage(WIDTH - SCATTER_SIZE, 0, SCATTER_SIZE, SCATTER_SIZE);
        damage(0, HEIGHT - SCATTER_SIZE, SCATTER_SIZE, SCATTER_SIZE);
    }
    wl_surface_commit(surf);
}

static void paint(int phase)
{
    int i;
    for (i = 0; i < WIDTH * HEIGHT; i++)
        px[i] = 0xFF000000u | ((i * 2654435761u) >> 8) | phase;
}

static void run_phase(const char *name, int kind)
{
    char label[32];
    long t0;
    int i;
    snprintf(label, sizeof label, "%s.begin", name);
    snap(label);
    t0 = now_ms();
    for (i = 0; i < PHASE_FRAMES; i++) {
        paint(i & 255);
        commit_with(kind, i);
        wl_display_roundtrip(dpy);
    }
    printf("wlzc: %s.commits=%d\nwlzc: %s.ms=%ld\n", name, PHASE_FRAMES, name, now_ms() - t0);
    snprintf(label, sizeof label, "%s.end", name);
    snap(label);
}

/* Firefox-like content: an ARGB subsurface over the whole window, opaque except for its rounded corners. */
static int corner_clear(int x, int y)
{
    int dx = x < CORNER_RADIUS ? CORNER_RADIUS - x : x - (WIDTH - 1 - CORNER_RADIUS);
    int dy = y < CORNER_RADIUS ? CORNER_RADIUS - y : y - (HEIGHT - 1 - CORNER_RADIUS);
    return dx > 0 && dy > 0 && dx * dx + dy * dy > CORNER_RADIUS * CORNER_RADIUS;
}

static void run_layer_phase(const char *name, struct wl_surface *layer, struct wl_buffer *lbuf, int w, int h)
{
    char label[32];
    long t0;
    int i;
    snprintf(label, sizeof label, "%s.begin", name);
    snap(label);
    t0 = now_ms();
    for (i = 0; i < PHASE_FRAMES; i++) {
        wl_surface_attach(layer, lbuf, 0, 0);
        wl_surface_damage_buffer(layer, (WIDTH - w) / 2, (HEIGHT - h) / 2, w, h);
        wl_surface_commit(layer);
        wl_display_roundtrip(dpy);
    }
    printf("wlzc: %s.commits=%d\nwlzc: %s.ms=%ld\n", name, PHASE_FRAMES, name, now_ms() - t0);
    snprintf(label, sizeof label, "%s.end", name);
    snap(label);
}

static void run_layer(void)
{
    uint32_t *lpx;
    struct wl_buffer *lbuf = shm_buffer(WL_SHM_FORMAT_ARGB8888, &lpx);
    struct wl_surface *layer = wl_compositor_create_surface(comp);
    struct wl_subsurface *sub = wl_subcompositor_get_subsurface(subcomp, layer, surf);
    int x, y;
    if (!lbuf)
        return;
    for (y = 0; y < HEIGHT; y++)
        for (x = 0; x < WIDTH; x++)
            lpx[y * WIDTH + x] = corner_clear(x, y) ? 0 : 0xFF000000u | ((x * 5) ^ (y * 7));
    run_layer_phase("layer_full", layer, lbuf, WIDTH, HEIGHT);
    run_layer_phase("layer_small", layer, lbuf, SMALL_SIZE, SMALL_SIZE);
    wl_subsurface_destroy(sub);
    wl_surface_destroy(layer);
}

/* One frame callback request per commit, the next commit waits for the callback: the callback rate is the pace the
 * compositor gives a client that renders as fast as it is allowed to. */
static void run_paced(void)
{
    long t0;
    int i;
    t0 = now_ms();
    frame_cbs = 0;
    for (i = 0; i < PACED_FRAMES; i++) {
        int before = frame_cbs;
        struct wl_callback *cb = wl_surface_frame(surf);
        wl_callback_add_listener(cb, &frame_l, NULL);
        paint(i & 255);
        commit_with(0, i);
        while (frame_cbs == before && now_ms() - t0 < 10000)
            pump_ms(1);
    }
    printf("wlzc: paced.frames=%d\nwlzc: paced.ms=%ld\n", frame_cbs, now_ms() - t0);
    fflush(stdout);
}

/* A minimized window must not be asked to draw: no callback may arrive while it is hidden. */
static void run_hidden(void)
{
    struct wl_callback *cb;
    xdg_toplevel_set_minimized(tl);
    wl_display_roundtrip(dpy);
    pump_ms(500);
    frame_cbs = 0;
    cb = wl_surface_frame(surf);
    wl_callback_add_listener(cb, &frame_l, NULL);
    commit_with(0, 0);
    pump_ms(HIDDEN_WAIT_MS);
    say("hidden.callbacks", frame_cbs);
}

int main(int argc, char **argv)
{
    struct wl_registry *reg;
    struct xdg_surface *xs;
    dpy = wl_display_connect(argc > 1 ? argv[1] : NULL);
    if (!dpy)
        return 1;
    reg = wl_display_get_registry(dpy);
    wl_registry_add_listener(reg, &reg_l, NULL);
    wl_display_roundtrip(dpy);
    if (!comp || !shm || !wmbase || !subcomp ||
        !(buf = shm_buffer(WL_SHM_FORMAT_XRGB8888, &px)))
        return 2;
    xdg_wm_base_add_listener(wmbase, &wm_l, NULL);
    surf = wl_compositor_create_surface(comp);
    xs = xdg_wm_base_get_xdg_surface(wmbase, surf);
    xdg_surface_add_listener(xs, &xs_l, NULL);
    tl = xdg_surface_get_toplevel(xs);
    xdg_toplevel_add_listener(tl, &tl_l, NULL);
    xdg_toplevel_set_title(tl, "wlzc");
    wl_surface_commit(surf);
    while (!configured && wl_display_dispatch(dpy) != -1)
        ;
    paint(0);
    commit_with(0, 0);
    wl_display_roundtrip(dpy);
    pump_ms(1500);
    run_phase("full", 0);
    run_phase("small", 1);
    run_phase("scatter", 2);
    run_paced();
    say("width", WIDTH);
    say("height", HEIGHT);
    run_layer();
    run_hidden();
    say("done", 1);
    pump_ms(600000);
    return 0;
}
