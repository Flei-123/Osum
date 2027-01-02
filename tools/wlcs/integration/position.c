/* SPDX-License-Identifier: GPL-2.0-only */
#include <stdio.h>
#include <string.h>

#include "osum.h"
#include "osum-test-control-client.h"

static void on_global(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version)
{
    (void)version;
    if (strcmp(interface, osum_test_control_v1_interface.name) == 0)
        *(struct osum_test_control_v1 **)data = wl_registry_bind(registry, name, &osum_test_control_v1_interface, 1);
}

static void on_global_remove(void *data, struct wl_registry *registry, uint32_t name)
{
    (void)data;
    (void)registry;
    (void)name;
}

static const struct wl_registry_listener listener = { on_global, on_global_remove };

/* The request goes over the test client's own connection, so wayd resolves the surface id itself. A private
 * queue keeps the round trips from dispatching the test's events behind its back. */
void osum_position_window(struct wl_display *display, struct wl_surface *surface, int x, int y)
{
    struct osum_test_control_v1 *control = NULL;
    struct wl_event_queue *queue = wl_display_create_queue(display);
    struct wl_display *wrapper = wl_proxy_create_wrapper(display);

    wl_proxy_set_queue((struct wl_proxy *)wrapper, queue);
    struct wl_registry *registry = wl_display_get_registry(wrapper);
    wl_proxy_wrapper_destroy(wrapper);
    wl_registry_add_listener(registry, &listener, &control);
    wl_display_roundtrip_queue(display, queue);
    if (control) {
        osum_test_control_v1_position_window(control, surface, x, y);
        osum_test_control_v1_destroy(control);
        wl_display_roundtrip_queue(display, queue);
    } else {
        fprintf(stderr, "wlcs: wayd offers no test control\n");
    }
    wl_registry_destroy(registry);
    wl_event_queue_destroy(queue);
}
