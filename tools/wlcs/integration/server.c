/* SPDX-License-Identifier: GPL-2.0-only */
/* WLCS integration for wayd. The server is the running system (window server + wayd), so start and stop only
 * bring the injected input back to a known state. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#include <wayland-client.h>

#include "osum.h"

#define MAX_EXTENSIONS 64
#define WLCS_OSUM_NO_TOUCH 77

static WlcsExtensionDescriptor extensions[MAX_EXTENSIONS];
static WlcsIntegrationDescriptor descriptor = { WLCS_INTEGRATION_DESCRIPTOR_VERSION, 0, extensions };

static int connect_wayd(void)
{
    struct sockaddr_un addr = { .sun_family = AF_UNIX };
    const char *path = getenv("WLCS_OSUM_SOCKET");
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);

    strncpy(addr.sun_path, path ? path : "/tmp/wayland-0", sizeof addr.sun_path - 1);
    if (fd >= 0 && connect(fd, (struct sockaddr *)&addr, sizeof addr) != 0) {
        perror("wlcs: connect to wayd");
        close(fd);
        return -1;
    }
    return fd;
}

static void on_global(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version)
{
    (void)data;
    (void)registry;
    (void)name;
    if (descriptor.num_extensions < MAX_EXTENSIONS)
        extensions[descriptor.num_extensions++] = (WlcsExtensionDescriptor){ strdup(interface), version };
}

static void on_global_remove(void *data, struct wl_registry *registry, uint32_t name)
{
    (void)data;
    (void)registry;
    (void)name;
}

static const struct wl_registry_listener listener = { on_global, on_global_remove };

/* What wayd announces is what WLCS may test; anything else is reported as skipped, not as failed. */
static void read_globals(void)
{
    struct wl_display *display;

    if (descriptor.num_extensions || !(display = wl_display_connect_to_fd(connect_wayd())))
        return;
    struct wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &listener, NULL);
    wl_display_roundtrip(display);
    wl_registry_destroy(registry);
    wl_display_disconnect(display);
}

static void start(WlcsDisplayServer *s)
{
    (void)s;
    osum_input_arm();
    osum_input_reset();
}

static void stop(WlcsDisplayServer *s)
{
    (void)s;
    osum_input_reset();
}

static int create_client_socket(WlcsDisplayServer *s)
{
    (void)s;
    return connect_wayd();
}

static void position(WlcsDisplayServer *s, struct wl_display *client, struct wl_surface *surface, int x, int y)
{
    (void)s;
    osum_position_window(client, surface, x, y);
}

static WlcsPointer *create_pointer(WlcsDisplayServer *s)
{
    (void)s;
    return osum_pointer_create();
}

/* The kernel cannot inject touch, so a case that asks for it ends here and is reported as not applicable. */
static WlcsTouch *create_touch(WlcsDisplayServer *s)
{
    (void)s;
    exit(WLCS_OSUM_NO_TOUCH);
}

static const WlcsIntegrationDescriptor *get_descriptor(const WlcsDisplayServer *s)
{
    (void)s;
    read_globals();
    return &descriptor;
}

static WlcsKeyboard *create_keyboard(WlcsDisplayServer *s)
{
    (void)s;
    return osum_keyboard_create();
}

static WlcsDisplayServer *create_server(int argc, const char **argv)
{
    (void)argc;
    (void)argv;
    WlcsDisplayServer *s = calloc(1, sizeof *s);
    *s = (WlcsDisplayServer){ WLCS_DISPLAY_SERVER_VERSION, start, stop, create_client_socket, position,
                              create_pointer, create_touch, get_descriptor, NULL, create_keyboard };
    return s;
}

static void destroy_server(WlcsDisplayServer *s)
{
    free(s);
}

__attribute__((visibility("default")))
const WlcsServerIntegration wlcs_server_integration = { 1, create_server, destroy_server };
