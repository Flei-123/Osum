/* SPDX-License-Identifier: GPL-2.0-only */
#include <linux/input-event-codes.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#include "osum.h"

#define SYS_OSUM_TIPP 1843
enum { TI_ARM = 1, TI_MOVE = 4, TI_BUTTON = 5, TI_SCAN = 6 };

/* Injection is asynchronous (kernel -> window server -> wayd); the suite assumes it has arrived. */
#define SETTLE_NS (60 * 1000 * 1000)

static int pointer_x, pointer_y;
static unsigned buttons;

static void settle(void)
{
    struct timespec t = { 0, SETTLE_NS };
    nanosleep(&t, NULL);
}

static void tipp(long what, long a1, long a2)
{
    if (syscall(SYS_OSUM_TIPP, what, a1, a2) < 0)
        perror("wlcs: input injection");
}

void osum_input_arm(void)
{
    tipp(TI_ARM, 0, 0);
}

static void move_to(int x, int y)
{
    pointer_x = x < 0 ? 0 : x;
    pointer_y = y < 0 ? 0 : y;
    tipp(TI_MOVE, pointer_x, pointer_y);
    settle();
}

static unsigned button_bit(int button)
{
    if (button == BTN_LEFT)
        return 1;
    if (button == BTN_RIGHT)
        return 2;
    return button == BTN_MIDDLE ? 4 : 0;
}

/* TI_BUTTON replaces the whole mask; with a2 == 0 the kernel releases everything. */
static void set_buttons(unsigned next)
{
    buttons = next;
    tipp(TI_BUTTON, buttons, buttons != 0);
    settle();
}

void osum_input_reset(void)
{
    if (buttons)
        set_buttons(0);
    move_to(0, 0);
}

static void move_absolute(WlcsPointer *p, wl_fixed_t x, wl_fixed_t y)
{
    (void)p;
    move_to(wl_fixed_to_int(x), wl_fixed_to_int(y));
}

static void move_relative(WlcsPointer *p, wl_fixed_t dx, wl_fixed_t dy)
{
    (void)p;
    move_to(pointer_x + wl_fixed_to_int(dx), pointer_y + wl_fixed_to_int(dy));
}

static void button_down(WlcsPointer *p, int button)
{
    (void)p;
    set_buttons(buttons | button_bit(button));
}

static void button_up(WlcsPointer *p, int button)
{
    (void)p;
    set_buttons(buttons & ~button_bit(button));
}

static void pointer_destroy(WlcsPointer *p)
{
    osum_input_reset();
    free(p);
}

WlcsPointer *osum_pointer_create(void)
{
    WlcsPointer *p = calloc(1, sizeof *p);
    *p = (WlcsPointer){ WLCS_POINTER_VERSION, move_absolute, move_relative, button_up, button_down, pointer_destroy };
    return p;
}

/* WLCS hands over evdev key codes; for the main block they equal the set-1 scancodes the kernel takes. */
static void key_down(WlcsKeyboard *k, int code)
{
    (void)k;
    tipp(TI_SCAN, code & 0x7F, 0);
    settle();
}

static void key_up(WlcsKeyboard *k, int code)
{
    (void)k;
    tipp(TI_SCAN, (code & 0x7F) | 0x80, 0);
    settle();
}

static void keyboard_destroy(WlcsKeyboard *k)
{
    free(k);
}

WlcsKeyboard *osum_keyboard_create(void)
{
    WlcsKeyboard *k = calloc(1, sizeof *k);
    *k = (WlcsKeyboard){ WLCS_KEYBOARD_VERSION, key_down, key_up, keyboard_destroy };
    return k;
}
