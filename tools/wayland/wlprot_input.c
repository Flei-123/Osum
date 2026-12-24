/* SPDX-License-Identifier: GPL-2.0-only
 * tools/wayland/wlprot_input.c -- text-input v3 and idle-inhibit part of the protocol test client.
 */
#include <stddef.h>
#include <sys/syscall.h>
#include <unistd.h>

#include "idle-inhibit-unstable-v1-client-protocol.h"
#include "text-input-unstable-v3-client-protocol.h"
#include "wlprot.h"

/* The kernel's session lock call; op 3 = milliseconds since the last user activity. */
#define SYS_SESSION_LOCK 1870
#define LOCK_OP_IDLE_MS 3

static void text_enter(void *d, struct zwp_text_input_v3 *t, struct wl_surface *s) { say("textinput enter own=%d", s == surface); }
static void text_leave(void *d, struct zwp_text_input_v3 *t, struct wl_surface *s) { say("textinput leave own=%d", s == surface); }
static void text_preedit(void *d, struct zwp_text_input_v3 *t, const char *text, int32_t begin, int32_t end) {}
static void text_commit(void *d, struct zwp_text_input_v3 *t, const char *text) {}
static void text_delete(void *d, struct zwp_text_input_v3 *t, uint32_t before, uint32_t after) {}
static void text_done(void *d, struct zwp_text_input_v3 *t, uint32_t serial) {}
static const struct zwp_text_input_v3_listener text_l = { text_enter, text_leave, text_preedit, text_commit, text_delete,
                                                         text_done };

void text_input_start(struct zwp_text_input_manager_v3 *manager)
{
    zwp_text_input_v3_add_listener(zwp_text_input_manager_v3_get_text_input(manager, seat), &text_l, NULL);
}

static long idle_ms(void) { return syscall(SYS_SESSION_LOCK, LOCK_OP_IDLE_MS, 0, 0); }

/* Nobody touches the machine here: the idle clock only stays low while a visible surface holds an inhibitor. */
void idle_steps(struct zwp_idle_inhibit_manager_v1 *manager)
{
    struct wl_surface *unseen = wl_compositor_create_surface(compositor);
    struct zwp_idle_inhibitor_v1 *inhibitor;

    pump(NULL, 3000);
    say("idle grows=%d", idle_ms() >= 2500);
    inhibitor = zwp_idle_inhibit_manager_v1_create_inhibitor(manager, surface);
    pump(NULL, 3000);
    say("idle inhibited=%d", idle_ms() >= 0 && idle_ms() < 2000);
    zwp_idle_inhibitor_v1_destroy(inhibitor);
    inhibitor = zwp_idle_inhibit_manager_v1_create_inhibitor(manager, unseen);
    pump(NULL, 3000);
    say("idle unseen-grows=%d", idle_ms() >= 2500);
    zwp_idle_inhibitor_v1_destroy(inhibitor);
    wl_surface_destroy(unseen);
}
