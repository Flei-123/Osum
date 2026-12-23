// SPDX-License-Identifier: GPL-2.0-only
// wldeco <socket> <case> <rrggbb>: one toplevel that negotiates its decoration as <case> says. A client that wants to
// draw its own bar paints a dark strip on top whatever the compositor answers (as VSCodium does), so a wrong answer
// shows as two bars. Prints the modes it was told.
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>

#include "server-decoration-client-protocol.h"
#include "xdg-decoration-unstable-v1-client-protocol.h"
#include "xdg-shell-client-protocol.h"

#define WIDTH 120
#define HEIGHT 100
#define STRIP_H 24
#define STRIP_ARGB 0xff101010u
#define SWITCH_AFTER_MS 3000
#define LIFE_MS 600000

static struct wl_compositor *compositor;
static struct wl_shm *shm;
static struct xdg_wm_base *wm_base;
static struct zxdg_decoration_manager_v1 *xdg_manager;
static struct org_kde_kwin_server_decoration_manager *kde_manager;
static const char *mode_case;
static int configured;

static void say(const char *what, unsigned value)
{
    printf("wldeco %s %s=%u\n", mode_case, what, value);
    fflush(stdout);
}

static void on_ping(void *data, struct xdg_wm_base *base, uint32_t serial) { xdg_wm_base_pong(base, serial); }
static const struct xdg_wm_base_listener ping_listener = { on_ping };

static void on_global(void *data, struct wl_registry *registry, uint32_t name, const char *iface, uint32_t version)
{
    if (!strcmp(iface, "wl_compositor"))
        compositor = wl_registry_bind(registry, name, &wl_compositor_interface, 1);
    else if (!strcmp(iface, "wl_shm"))
        shm = wl_registry_bind(registry, name, &wl_shm_interface, 1);
    else if (!strcmp(iface, "xdg_wm_base")) {
        wm_base = wl_registry_bind(registry, name, &xdg_wm_base_interface, 1);
        xdg_wm_base_add_listener(wm_base, &ping_listener, NULL);
    } else if (!strcmp(iface, "zxdg_decoration_manager_v1"))
        xdg_manager = wl_registry_bind(registry, name, &zxdg_decoration_manager_v1_interface, 1);
    else if (!strcmp(iface, "org_kde_kwin_server_decoration_manager"))
        kde_manager = wl_registry_bind(registry, name, &org_kde_kwin_server_decoration_manager_interface, 1);
}
static void on_global_remove(void *data, struct wl_registry *registry, uint32_t name) {}
static const struct wl_registry_listener registry_listener = { on_global, on_global_remove };

static void on_surface_configure(void *data, struct xdg_surface *surface, uint32_t serial)
{
    xdg_surface_ack_configure(surface, serial);
    configured = 1;
}
static const struct xdg_surface_listener surface_listener = { on_surface_configure };

static void on_xdg_mode(void *data, struct zxdg_toplevel_decoration_v1 *deco, uint32_t mode) { say("xdg-mode", mode); }
static const struct zxdg_toplevel_decoration_v1_listener xdg_listener = { on_xdg_mode };

static void on_kde_mode(void *data, struct org_kde_kwin_server_decoration *deco, uint32_t mode) { say("kde-mode", mode); }
static const struct org_kde_kwin_server_decoration_listener kde_listener = { on_kde_mode };

static struct wl_buffer *make_buffer(uint32_t colour, int strip)
{
    size_t size = WIDTH * HEIGHT * 4;
    int fd = memfd_create("wldeco", MFD_CLOEXEC);
    if (fd < 0 || ftruncate(fd, size) != 0)
        exit(2);
    uint32_t *pixels = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (pixels == MAP_FAILED)
        exit(2);
    for (int i = 0; i < WIDTH * HEIGHT; i++)
        pixels[i] = strip && i < WIDTH * STRIP_H ? STRIP_ARGB : colour;
    struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, size);
    struct wl_buffer *buffer = wl_shm_pool_create_buffer(pool, 0, WIDTH, HEIGHT, WIDTH * 4, WL_SHM_FORMAT_ARGB8888);
    wl_shm_pool_destroy(pool);
    close(fd);
    return buffer;
}

static void pump(struct wl_display *display, long ms)
{
    struct timespec start, now;
    clock_gettime(CLOCK_MONOTONIC, &start);
    do {
        struct pollfd pfd = { wl_display_get_fd(display), POLLIN, 0 };
        while (wl_display_prepare_read(display) != 0)
            wl_display_dispatch_pending(display);
        wl_display_flush(display);
        if (poll(&pfd, 1, 20) > 0)
            wl_display_read_events(display);
        else
            wl_display_cancel_read(display);
        wl_display_dispatch_pending(display);
        clock_gettime(CLOCK_MONOTONIC, &now);
    } while ((now.tv_sec - start.tv_sec) * 1000 + (now.tv_nsec - start.tv_nsec) / 1000000 < ms);
}

static void show(struct wl_surface *surface, uint32_t colour, int strip)
{
    wl_surface_attach(surface, make_buffer(colour, strip), 0, 0);
    wl_surface_damage(surface, 0, 0, WIDTH, HEIGHT);
    wl_surface_commit(surface);
}

int main(int argc, char **argv)
{
    if (argc != 4)
        return 2;
    mode_case = argv[2];
    uint32_t colour = 0xff000000u | (uint32_t)strtoul(argv[3], NULL, 16);
    struct wl_display *display = wl_display_connect(argv[1]);
    if (!display)
        return 2;
    wl_registry_add_listener(wl_display_get_registry(display), &registry_listener, NULL);
    wl_display_roundtrip(display);
    if (!compositor || !shm || !wm_base || !xdg_manager || !kde_manager)
        return 3;

    struct wl_surface *surface = wl_compositor_create_surface(compositor);
    struct xdg_surface *xdg = xdg_wm_base_get_xdg_surface(wm_base, surface);
    xdg_surface_add_listener(xdg, &surface_listener, NULL);
    struct xdg_toplevel *toplevel = xdg_surface_get_toplevel(xdg);
    xdg_toplevel_set_title(toplevel, mode_case);
    struct zxdg_toplevel_decoration_v1 *deco = NULL;
    int strip = !strcmp(mode_case, "none") || !strcmp(mode_case, "xdg-client") || !strcmp(mode_case, "kde-client");
    if (!strncmp(mode_case, "xdg-", 4)) {
        deco = zxdg_decoration_manager_v1_get_toplevel_decoration(xdg_manager, toplevel);
        zxdg_toplevel_decoration_v1_add_listener(deco, &xdg_listener, NULL);
        if (!strcmp(mode_case, "xdg-client"))
            zxdg_toplevel_decoration_v1_set_mode(deco, ZXDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE);
        if (!strcmp(mode_case, "xdg-switch"))
            zxdg_toplevel_decoration_v1_set_mode(deco, ZXDG_TOPLEVEL_DECORATION_V1_MODE_SERVER_SIDE);
    } else if (!strncmp(mode_case, "kde-", 4)) {
        struct org_kde_kwin_server_decoration *kde = org_kde_kwin_server_decoration_manager_create(kde_manager, surface);
        org_kde_kwin_server_decoration_add_listener(kde, &kde_listener, NULL);
        if (!strcmp(mode_case, "kde-client")) {
            // Twice on purpose: a repeated request must not be answered again (GTK would loop).
            org_kde_kwin_server_decoration_request_mode(kde, ORG_KDE_KWIN_SERVER_DECORATION_MODE_CLIENT);
            org_kde_kwin_server_decoration_request_mode(kde, ORG_KDE_KWIN_SERVER_DECORATION_MODE_CLIENT);
        }
    }
    wl_surface_commit(surface);
    while (!configured && wl_display_dispatch(display) >= 0)
        ;
    show(surface, colour, strip);
    if (!strcmp(mode_case, "xdg-switch")) {
        pump(display, SWITCH_AFTER_MS);
        zxdg_toplevel_decoration_v1_set_mode(deco, ZXDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE);
        show(surface, colour, 1);
    }
    pump(display, 500);
    say("shown", 1);
    pump(display, LIFE_MS);
    return 0;
}
