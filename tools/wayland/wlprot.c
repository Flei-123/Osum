/* SPDX-License-Identifier: GPL-2.0-only
 * tools/wayland/wlprot.c -- test client of gate protocols.sh: one real libwayland client per new global of wayd.
 *
 *   wlprot <socket> A   walks through every protocol; needs ONE key press from the host (the input serial)
 *   wlprot <socket> B   waits for A to finish, then opens a window: takes the focus and pastes what A marked
 *
 * Every result is a line "wlprot[X] key=value" on stdout.
 */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#include <wayland-client.h>
#include "fractional-scale-v1-client-protocol.h"
#include "idle-inhibit-unstable-v1-client-protocol.h"
#include "presentation-time-client-protocol.h"
#include "primary-selection-unstable-v1-client-protocol.h"
#include "text-input-unstable-v3-client-protocol.h"
#include "xdg-activation-v1-client-protocol.h"
#include "xdg-output-unstable-v1-client-protocol.h"
#include "xdg-shell-client-protocol.h"

#define W 160
#define H 100
#define MIME "text/plain"
#define MARKED "marked by A"
#define A_FINISHED "/tmp/wlprot.a-finished"
/* The kernel's session lock call; op 3 = milliseconds since the last user activity. */
#define SYS_SESSION_LOCK 1870
#define LOCK_OP_IDLE_MS 3

static char role;
static struct wl_display *display;
static struct wl_compositor *compositor;
static struct wl_shm *shm;
static struct wl_seat *seat;
static struct wl_output *output;
static struct xdg_wm_base *wm_base;
static struct zxdg_output_manager_v1 *xdg_outputs;
static struct wp_presentation *presentation;
static struct wp_fractional_scale_manager_v1 *fractions;
static struct xdg_activation_v1 *activation;
static struct zwp_primary_selection_device_manager_v1 *primaries;
static struct zwp_primary_selection_offer_v1 *offer;
static struct zwp_text_input_manager_v3 *text_inputs;
static struct zwp_idle_inhibit_manager_v1 *inhibitors;

static struct wl_surface *surface;
static struct xdg_toplevel *toplevel;
static struct wl_buffer *buffer;
static int configured, got_key, offer_ready, frames_done, presented, discarded, cancelled;
static uint32_t key_serial, clock_id = 99;
static char token[64];

static void say(const char *format, ...)
{
    va_list arguments;

    printf("wlprot[%c] ", role);
    va_start(arguments, format);
    vprintf(format, arguments);
    va_end(arguments);
    printf("\n");
}

static long now_ms(void)
{
    struct timespec t;

    clock_gettime(CLOCK_MONOTONIC, &t);
    return (long)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

/* Dispatches events for at most `ms` or until *flag is set. */
static int pump(const int *flag, int ms)
{
    long end = now_ms() + ms;

    while (!(flag && *flag)) {
        long left = end - now_ms();
        struct pollfd p = { wl_display_get_fd(display), POLLIN, 0 };

        if (left <= 0)
            break;
        wl_display_dispatch_pending(display);
        if (flag && *flag)
            break;
        wl_display_flush(display);
        if (poll(&p, 1, left > 50 ? 50 : (int)left) > 0 && wl_display_dispatch(display) < 0) {
            say("connection lost error=%d", wl_display_get_error(display));
            exit(1);
        }
    }
    return flag ? *flag : 0;
}

/* ---- globals ---- */
static void wm_ping(void *d, struct xdg_wm_base *b, uint32_t serial) { xdg_wm_base_pong(b, serial); }
static const struct xdg_wm_base_listener wm_l = { wm_ping };
static void clock_event(void *d, struct wp_presentation *p, uint32_t id) { clock_id = id; }
static const struct wp_presentation_listener presentation_l = { clock_event };

static void global(void *d, struct wl_registry *registry, uint32_t id, const char *interface, uint32_t version)
{
#define TAKE(variable, type, v) \
    if (!strcmp(interface, type##_interface.name)) \
        variable = wl_registry_bind(registry, id, &type##_interface, v)

    TAKE(compositor, wl_compositor, 4);
    TAKE(shm, wl_shm, 1);
    TAKE(seat, wl_seat, 5);
    TAKE(output, wl_output, 2);
    TAKE(wm_base, xdg_wm_base, 1);
    TAKE(xdg_outputs, zxdg_output_manager_v1, 2);
    TAKE(presentation, wp_presentation, 1);
    TAKE(fractions, wp_fractional_scale_manager_v1, 1);
    TAKE(activation, xdg_activation_v1, 1);
    TAKE(primaries, zwp_primary_selection_device_manager_v1, 1);
    TAKE(text_inputs, zwp_text_input_manager_v3, 1);
    TAKE(inhibitors, zwp_idle_inhibit_manager_v1, 1);
}
static void global_remove(void *d, struct wl_registry *r, uint32_t id) {}
static const struct wl_registry_listener registry_l = { global, global_remove };

/* ---- xdg_output, fractional scale ---- */
static int screen_w, screen_h;
static void mode(void *d, struct wl_output *o, uint32_t flags, int32_t w, int32_t h, int32_t refresh)
{
    screen_w = w;
    screen_h = h;
}
static void geometry(void *d, struct wl_output *o, int32_t x, int32_t y, int32_t pw, int32_t ph, int32_t subpixel,
                     const char *make, const char *model, int32_t transform) {}
static void mode_done(void *d, struct wl_output *o) {}
static void output_scale(void *d, struct wl_output *o, int32_t factor) {}
static const struct wl_output_listener screen_l = { geometry, mode, mode_done, output_scale };

static int output_done;
static void out_position(void *d, struct zxdg_output_v1 *o, int32_t x, int32_t y) { say("output position=%d,%d", x, y); }
static void out_size(void *d, struct zxdg_output_v1 *o, int32_t w, int32_t h)
{
    say("output size=%dx%d of=%dx%d", w, h, screen_w, screen_h);
}
static void out_done(void *d, struct zxdg_output_v1 *o) { output_done = 1; }
static void out_name(void *d, struct zxdg_output_v1 *o, const char *name) { say("output name=%s", name); }
static void out_description(void *d, struct zxdg_output_v1 *o, const char *text) {}
static const struct zxdg_output_v1_listener output_l = { out_position, out_size, out_done, out_name, out_description };

static int scale_seen;
static void preferred(void *d, struct wp_fractional_scale_v1 *f, uint32_t scale)
{
    say("fractional preferred=%u", scale);
    scale_seen = 1;
}
static const struct wp_fractional_scale_v1_listener fraction_l = { preferred };

/* ---- window ---- */
static void surface_configure(void *d, struct xdg_surface *s, uint32_t serial)
{
    xdg_surface_ack_configure(s, serial);
    configured = 1;
}
static const struct xdg_surface_listener surface_l = { surface_configure };
static void top_configure(void *d, struct xdg_toplevel *t, int32_t w, int32_t h, struct wl_array *states) {}
static void top_close(void *d, struct xdg_toplevel *t) {}
static const struct xdg_toplevel_listener top_l = { top_configure, top_close };

static struct wl_buffer *make_buffer(void)
{
    int size = W * H * 4;
    int fd = syscall(SYS_memfd_create, "wlprot", 0);
    struct wl_shm_pool *pool;
    struct wl_buffer *made;
    uint32_t *pixels;

    if (fd < 0 || ftruncate(fd, size) != 0)
        exit(1);
    pixels = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (pixels == MAP_FAILED)
        exit(1);
    for (int i = 0; i < W * H; i++)
        pixels[i] = role == 'A' ? 0xff206040 : 0xff604020;
    pool = wl_shm_create_pool(shm, fd, size);
    made = wl_shm_pool_create_buffer(pool, 0, W, H, W * 4, WL_SHM_FORMAT_XRGB8888);
    wl_shm_pool_destroy(pool);
    close(fd);
    return made;
}

static void open_window(void)
{
    struct xdg_surface *xs;

    surface = wl_compositor_create_surface(compositor);
    xs = xdg_wm_base_get_xdg_surface(wm_base, surface);
    xdg_surface_add_listener(xs, &surface_l, NULL);
    toplevel = xdg_surface_get_toplevel(xs);
    xdg_toplevel_add_listener(toplevel, &top_l, NULL);
    xdg_toplevel_set_title(toplevel, role == 'A' ? "wlprot A" : "wlprot B");
    wl_surface_commit(surface);
    pump(&configured, 5000);
    buffer = make_buffer();
    wl_surface_attach(surface, buffer, 0, 0);
    wl_surface_damage(surface, 0, 0, W, H);
}

/* ---- text input ---- */
static void text_enter(void *d, struct zwp_text_input_v3 *t, struct wl_surface *s) { say("textinput enter own=%d", s == surface); }
static void text_leave(void *d, struct zwp_text_input_v3 *t, struct wl_surface *s) { say("textinput leave own=%d", s == surface); }
static void text_preedit(void *d, struct zwp_text_input_v3 *t, const char *text, int32_t begin, int32_t end) {}
static void text_commit(void *d, struct zwp_text_input_v3 *t, const char *text) {}
static void text_delete(void *d, struct zwp_text_input_v3 *t, uint32_t before, uint32_t after) {}
static void text_done(void *d, struct zwp_text_input_v3 *t, uint32_t serial) {}
static const struct zwp_text_input_v3_listener text_l = { text_enter, text_leave, text_preedit, text_commit, text_delete,
                                                         text_done };

/* ---- idle inhibit ---- */
static long idle_ms(void) { return syscall(SYS_SESSION_LOCK, LOCK_OP_IDLE_MS, 0, 0); }

/* Nobody touches the machine here: the idle clock only stays low while a visible surface holds an inhibitor. */
static void idle_steps(void)
{
    struct wl_surface *unseen = wl_compositor_create_surface(compositor);
    struct zwp_idle_inhibitor_v1 *inhibitor;

    pump(NULL, 3000);
    say("idle grows=%d", idle_ms() >= 2500);
    inhibitor = zwp_idle_inhibit_manager_v1_create_inhibitor(inhibitors, surface);
    pump(NULL, 3000);
    say("idle inhibited=%d", idle_ms() >= 0 && idle_ms() < 2000);
    zwp_idle_inhibitor_v1_destroy(inhibitor);
    inhibitor = zwp_idle_inhibit_manager_v1_create_inhibitor(inhibitors, unseen);
    pump(NULL, 3000);
    say("idle unseen-grows=%d", idle_ms() >= 2500);
    zwp_idle_inhibitor_v1_destroy(inhibitor);
    wl_surface_destroy(unseen);
}

/* ---- presentation ---- */
static long presented_ms;
static uint32_t refresh_ns;
static void fb_output(void *d, struct wp_presentation_feedback *f, struct wl_output *o) {}
static void fb_presented(void *d, struct wp_presentation_feedback *f, uint32_t hi, uint32_t lo, uint32_t nsec,
                         uint32_t refresh, uint32_t seq_hi, uint32_t seq_lo, uint32_t flags)
{
    presented_ms = (long)(((uint64_t)hi << 32) | lo) * 1000 + nsec / 1000000;
    refresh_ns = refresh;
    presented = 1;
}
static void fb_discarded(void *d, struct wp_presentation_feedback *f) { discarded = 1; }
static const struct wp_presentation_feedback_listener feedback_l = { fb_output, fb_presented, fb_discarded };

static void presentation_steps(void)
{
    struct wl_surface *unused;
    long before = now_ms();

    wp_presentation_feedback_add_listener(wp_presentation_feedback(presentation, surface), &feedback_l, NULL);
    wl_surface_commit(surface);
    pump(&presented, 5000);
    long late = now_ms() - presented_ms;
    say("presentation clock=%u presented=%d refresh=%u monotonic=%d", clock_id, presented, refresh_ns,
        presented && presented_ms >= before - 20 && late >= -20);

    unused = wl_compositor_create_surface(compositor);
    wp_presentation_feedback_add_listener(wp_presentation_feedback(presentation, unused), &feedback_l, NULL);
    wl_surface_destroy(unused);
    pump(&discarded, 5000);
    say("presentation discarded=%d", discarded);
}

/* ---- primary selection ---- */
static void offer_type(void *d, struct zwp_primary_selection_offer_v1 *o, const char *mime) {}
static const struct zwp_primary_selection_offer_v1_listener offer_l = { offer_type };
static void device_offer(void *d, struct zwp_primary_selection_device_v1 *dev, struct zwp_primary_selection_offer_v1 *o)
{
    zwp_primary_selection_offer_v1_add_listener(o, &offer_l, NULL);
}
static void device_selection(void *d, struct zwp_primary_selection_device_v1 *dev, struct zwp_primary_selection_offer_v1 *o)
{
    offer = o;
    offer_ready = o != NULL;
}
static const struct zwp_primary_selection_device_v1_listener device_l = { device_offer, device_selection };

static void source_send(void *d, struct zwp_primary_selection_source_v1 *s, const char *mime, int32_t fd)
{
    if (write(fd, MARKED, strlen(MARKED)) < 0)
        say("primary write errno=%d", errno);
    close(fd);
}
static void source_cancelled(void *d, struct zwp_primary_selection_source_v1 *s) { cancelled = 1; }
static const struct zwp_primary_selection_source_v1_listener source_l = { source_send, source_cancelled };

static struct zwp_primary_selection_source_v1 *new_source(void)
{
    struct zwp_primary_selection_source_v1 *source = zwp_primary_selection_device_manager_v1_create_source(primaries);

    zwp_primary_selection_source_v1_add_listener(source, &source_l, NULL);
    zwp_primary_selection_source_v1_offer(source, MIME);
    return source;
}

/* Receives the current offer; the owner (maybe this very client) answers while we pump. */
static void paste(const char *key)
{
    char text[64] = "";
    int ends[2], got = 0;
    long end = now_ms() + 5000;

    if (!offer || pipe(ends) != 0) {
        say("primary %s=(none)", key);
        return;
    }
    zwp_primary_selection_offer_v1_receive(offer, MIME, ends[1]);
    close(ends[1]);
    while (now_ms() < end) {
        struct pollfd p = { ends[0], POLLIN, 0 };

        pump(NULL, 50);
        if (poll(&p, 1, 0) > 0) {
            int n = read(ends[0], text + got, sizeof text - 1 - got);

            if (n <= 0)
                break;
            got += n;
        }
    }
    close(ends[0]);
    say("primary %s=%s", key, text);
}

static void primary_steps(struct zwp_primary_selection_device_v1 *device)
{
    zwp_primary_selection_device_v1_set_selection(device, new_source(), key_serial + 100000);
    pump(&cancelled, 3000);
    say("primary bad-serial-cancelled=%d", cancelled);
    offer_ready = 0;
    zwp_primary_selection_device_v1_set_selection(device, new_source(), key_serial);
    pump(&offer_ready, 3000);
    paste("self");
}

/* ---- activation ---- */
static void token_done(void *d, struct xdg_activation_token_v1 *t, const char *text)
{
    snprintf(token, sizeof token, "%s", text);
}
static const struct xdg_activation_token_v1_listener token_l = { token_done };

static void frame_done(void *d, struct wl_callback *cb, uint32_t time)
{
    wl_callback_destroy(cb);
    frames_done = 1;
}
static const struct wl_callback_listener frame_l = { frame_done };

static void activation_steps(void)
{
    struct xdg_activation_token_v1 *t = xdg_activation_v1_get_activation_token(activation);

    xdg_activation_token_v1_add_listener(t, &token_l, NULL);
    xdg_activation_token_v1_set_serial(t, key_serial, seat);
    xdg_activation_token_v1_commit(t);
    wl_display_roundtrip(display);
    say("activation token=%s", token);
    xdg_activation_token_v1_destroy(t);

    /* A minimised window gets no frame callbacks: that is how a client can tell whether it came back. */
    xdg_toplevel_set_minimized(toplevel);
    wl_display_roundtrip(display);
    /* The window counts as hidden only once the minimise animation is over. */
    pump(NULL, 1500);
    frames_done = 0;
    wl_callback_add_listener(wl_surface_frame(surface), &frame_l, NULL);
    wl_surface_commit(surface);
    pump(&frames_done, 1500);
    say("activation minimised-held=%d", !frames_done);
    xdg_activation_v1_activate(activation, "wayd-999999", surface);
    pump(&frames_done, 1500);
    say("activation bogus-held=%d", !frames_done);
    xdg_activation_v1_activate(activation, token, surface);
    pump(&frames_done, 3000);
    say("activation restored=%d", frames_done);
}

/* ---- keyboard: the serial of the first key press ---- */
static void kb_keymap(void *d, struct wl_keyboard *k, uint32_t format, int32_t fd, uint32_t size) { close(fd); }
static void kb_enter(void *d, struct wl_keyboard *k, uint32_t serial, struct wl_surface *s, struct wl_array *keys) {}
static void kb_leave(void *d, struct wl_keyboard *k, uint32_t serial, struct wl_surface *s) {}
static void kb_key(void *d, struct wl_keyboard *k, uint32_t serial, uint32_t time, uint32_t key, uint32_t state)
{
    if (state == WL_KEYBOARD_KEY_STATE_PRESSED && !got_key) {
        key_serial = serial;
        got_key = 1;
    }
}
static void kb_modifiers(void *d, struct wl_keyboard *k, uint32_t serial, uint32_t a, uint32_t b, uint32_t c, uint32_t g) {}
static void kb_repeat(void *d, struct wl_keyboard *k, int32_t rate, int32_t delay) {}
static const struct wl_keyboard_listener keyboard_l = { kb_keymap, kb_enter, kb_leave, kb_key, kb_modifiers, kb_repeat };

int main(int argc, char **argv)
{
    struct zwp_primary_selection_device_v1 *device;
    struct zxdg_output_v1 *xo;
    struct wl_surface *probe;

    setvbuf(stdout, NULL, _IOLBF, 0);
    if (argc != 3)
        return 2;
    role = argv[2][0];
    display = wl_display_connect(argv[1]);
    if (!display) {
        say("no display");
        return 1;
    }
    wl_registry_add_listener(wl_display_get_registry(display), &registry_l, NULL);
    wl_display_roundtrip(display);
    if (output)
        wl_output_add_listener(output, &screen_l, NULL);
    say("globals output=%d presentation=%d fractional=%d activation=%d primary=%d textinput=%d inhibit=%d",
        xdg_outputs != NULL, presentation != NULL, fractions != NULL, activation != NULL, primaries != NULL,
        text_inputs != NULL, inhibitors != NULL);
    if (!compositor || !shm || !seat || !wm_base || !xdg_outputs || !presentation || !fractions || !activation || !primaries || !text_inputs || !inhibitors)
        return 1;
    xdg_wm_base_add_listener(wm_base, &wm_l, NULL);
    wp_presentation_add_listener(presentation, &presentation_l, NULL);
    wl_keyboard_add_listener(wl_seat_get_keyboard(seat), &keyboard_l, NULL);
    device = zwp_primary_selection_device_manager_v1_get_device(primaries, seat);
    zwp_primary_selection_device_v1_add_listener(device, &device_l, NULL);
    zwp_text_input_v3_add_listener(zwp_text_input_manager_v3_get_text_input(text_inputs, seat), &text_l, NULL);

    if (role == 'B') {
        long end = now_ms() + 180000;

        while (access(A_FINISHED, F_OK) != 0 && now_ms() < end)
            pump(NULL, 500);
        open_window();
        wl_surface_commit(surface);
        pump(&offer_ready, 8000);
        paste("peer");
        say("done");
        pump(NULL, 600000);
        return 0;
    }
    xo = zxdg_output_manager_v1_get_xdg_output(xdg_outputs, output);
    zxdg_output_v1_add_listener(xo, &output_l, NULL);
    pump(&output_done, 3000);
    say("output done=%d", output_done);
    probe = wl_compositor_create_surface(compositor);
    wp_fractional_scale_v1_add_listener(wp_fractional_scale_manager_v1_get_fractional_scale(fractions, probe), &fraction_l, NULL);
    pump(&scale_seen, 3000);

    open_window();
    presentation_steps();
    say("waiting for a key");
    if (!pump(&got_key, 120000)) {
        say("no key");
        return 1;
    }
    primary_steps(device);
    idle_steps();
    activation_steps();
    close(open(A_FINISHED, O_CREAT | O_WRONLY, 0600));
    say("done");
    pump(NULL, 600000);
    return 0;
}
