/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef OSUM_WLCS_H
#define OSUM_WLCS_H

#include <stdint.h>
#include <wlcs/display_server.h>
#include <wlcs/keyboard.h>
#include <wlcs/pointer.h>

/* Kernel input injection (kernel/sys/sys/sxnumosum.fi): the same path remote control uses, so the window
 * server's hit testing and grabs are exercised, not bypassed. */
void osum_input_arm(void);
void osum_input_reset(void);
WlcsPointer *osum_pointer_create(void);
WlcsKeyboard *osum_keyboard_create(void);

void osum_position_window(struct wl_display *display, struct wl_surface *surface, int x, int y);

#endif
