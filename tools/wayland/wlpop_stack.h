// SPDX-License-Identifier: GPL-2.0-only
// Key-driven stacking scenarios of wlpop (submenu, minimised owner, popup of an unfocused window, dying owner).
// Included by wlpop.c after open_popup(); the driver is tools/wayland/popup_stack.sh.

// evdev codes of the command keys wayd sends
#define CMD_POPUP 25 // p: grabbing popup
#define CMD_SUB 31 // s: submenu of that popup
#define CMD_MINIMIZE 50 // m: minimise the toplevel
#define CMD_LATE 38 // l: popup later, without user action
#define CMD_QUIT 16 // q: exit at once, popups still open

#define SUB_COLOUR 0xFF0000E0u
#define SUB_X 90
#define SUB_Y 30
#define LATE_DELAY_MS 6000L
#define LATE_HOLD_MS 6000L

static struct wl_surface *sub_surface;
static struct xdg_surface *sub_xdg;
static struct xdg_popup *sub_obj;
static int sub_configured;
static int sub_gone;
static long late_at;
static long late_minimize_at;

static void sub_conf(void *d, struct xdg_surface *xs, uint32_t serial)
{
    xdg_surface_ack_configure(xs, serial);
    sub_configured = 1;
}
static const struct xdg_surface_listener sub_xs_l = { sub_conf };

static void sub_done(void *d, struct xdg_popup *p)
{
    sub_gone = 1;
    say("submenu done");
}
static const struct xdg_popup_listener sub_l = { pp_configure, sub_done, pp_repositioned };

static void open_sub(void)
{
    struct xdg_positioner *pos = make_positioner();
    struct wl_buffer *b;
    if (!popup_surface || sub_surface)
        return;
    xdg_positioner_set_anchor_rect(pos, SUB_X, SUB_Y, 1, 1);
    sub_surface = wl_compositor_create_surface(comp);
    sub_xdg = xdg_wm_base_get_xdg_surface(wmbase, sub_surface);
    xdg_surface_add_listener(sub_xdg, &sub_xs_l, NULL);
    sub_obj = xdg_surface_get_popup(sub_xdg, popup_xdg, pos);
    xdg_popup_add_listener(sub_obj, &sub_l, NULL);
    xdg_popup_grab(sub_obj, seat, 1);
    xdg_positioner_destroy(pos);
    sub_configured = 0;
    sub_gone = 0;
    wl_surface_commit(sub_surface);
    while (!sub_configured && wl_display_dispatch(dpy) != -1)
        ;
    b = make_solid(POPUP_W, POPUP_H, SUB_COLOUR, 0);
    wl_surface_attach(sub_surface, b, 0, 0);
    wl_surface_damage(sub_surface, 0, 0, POPUP_W, POPUP_H);
    wl_surface_commit(sub_surface);
    wl_display_roundtrip(dpy);
    say("submenu up");
}

static void drop_sub(void)
{
    if (!sub_surface)
        return;
    xdg_popup_destroy(sub_obj);
    xdg_surface_destroy(sub_xdg);
    wl_surface_destroy(sub_surface);
    sub_surface = NULL;
    say("submenu destroyed");
}

static void run_command(uint32_t key)
{
    if (key == CMD_POPUP && !popup_surface) {
        open_popup(0);
    } else if (key == CMD_SUB) {
        open_sub();
    } else if (key == CMD_MINIMIZE) {
        xdg_toplevel_set_minimized(parent_toplevel);
        say("minimise requested");
    } else if (key == CMD_LATE) {
        late_at = now_ms() + LATE_DELAY_MS;
        say("late popup armed");
    } else if (key == CMD_QUIT) {
        say("quitting with popups open");
        _exit(0);
    }
}

static void stack_tick(void)
{
    if (sub_gone)
        drop_sub();
    if (pending_key) {
        uint32_t key = pending_key;
        pending_key = 0;
        run_command(key);
    }
    if (late_at && now_ms() >= late_at && !popup_surface) {
        late_at = 0;
        open_popup(0);
        say("late popup up");
        late_minimize_at = now_ms() + LATE_HOLD_MS;
    }
    if (late_minimize_at && now_ms() >= late_minimize_at) {
        late_minimize_at = 0;
        run_command(CMD_MINIMIZE);
    }
}
