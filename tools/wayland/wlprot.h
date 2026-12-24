/* SPDX-License-Identifier: GPL-2.0-only
 * What the parts of the protocol test client (wlprot*.c) share.
 */
#ifndef WLPROT_H
#define WLPROT_H

#include <stdint.h>
#include <wayland-client.h>

extern struct wl_display *display;
extern struct wl_compositor *compositor;
extern struct wl_seat *seat;
extern struct wl_surface *surface; /* the surface of the window */

/* One result line: "wlprot[X] key=value". */
void say(const char *format, ...);
long now_ms(void);
/* Dispatches events for at most `ms` or until *flag is set. */
int pump(const int *flag, int ms);

/* wlprot_primary.c */
struct zwp_primary_selection_device_manager_v1;
void primary_start(struct zwp_primary_selection_device_manager_v1 *manager);
void primary_steps(uint32_t key_serial);
int primary_wait_offer(int ms);
void primary_paste(const char *key);

/* wlprot_input.c */
struct zwp_text_input_manager_v3;
struct zwp_idle_inhibit_manager_v1;
void text_input_start(struct zwp_text_input_manager_v3 *manager);
void idle_steps(struct zwp_idle_inhibit_manager_v1 *manager);

#endif
