/* SPDX-License-Identifier: GPL-2.0-only
 * tools/wayland/wlin.c -- A LINUX WAYLAND PROGRAM THAT LOGS WHAT THE SEAT SENDS AND TALKS CLIPBOARD.
 *
 * Plain C against libwayland-client and xdg-shell, static musl, the way weston-simple-shm is built (tools/wayland/input.sh). It
 * opens one 200x120 window and writes every keyboard, pointer and data device event it gets to standard output:
 *
 *   wlin[A]: keymap fmt=1 size=64434 crc=0x1234abcd head=xkb_keymap
 *   wlin[A]: kb enter serial=102 surface=ours
 *   wlin[A]: key serial=105 key=30 state=1
 *   wlin[A]: mods depressed=1
 *   wlin[A]: ptr enter serial=120 x=40 y=30
 *   wlin[A]: ptr motion x=41 y=30
 *   wlin[A]: ptr button serial=121 button=272 state=1
 *   wlin[A]: paste=hello      selection=none     source send mime=... wrote=5     source cancelled
 *
 *   wlin <socket> <seconds> <name> [copy=TEXT] [paste] [badserial] [noseat] [sub] [proto] [cursor=N] [badcursor=N] [hidecursor] [forms]
 *
 *   copy=TEXT   at the FIRST key press: make a wl_data_source, offer text, set_selection(source, the serial of that key)
 *   badserial   at the first key press: set_selection with a serial that was never given (must be refused: `source cancelled`)
 *   dragtext=T  the text a source of this program sends (copy=TEXT sets it too)
 *   dragsrc     the D key arms a drag: the next button press starts wl_data_device.start_drag with a text source
 *   dragicon    the drag carries an icon surface (tools/wayland/wlicon.h)
 *   dragdst     a drag that enters accepts text/plain;charset=utf-8 (copy), reads it on drop and calls finish
 *   paste       when a selection arrives: receive it through a pipe and print paste=...  (the pipe is read without blocking, 3 s)
 *   sub         bind wl_subcompositor, make two sub-surfaces of the window (16x16 magenta at (150,70), 16x16 green at (-8,-8) =
 *               partly outside the window), commit, roundtrip; prints `sub: up` / `sub: no wl_subcompositor`
 *   proto       bind wp_viewporter + zxdg_decoration_manager_v1: get_viewport + set_destination, get_toplevel_decoration + set_mode(client side),
 *               roundtrip; prints `proto: viewport ok deco-mode=<n>` (server must answer 1 = client side, as asked) or `proto: no viewporter/decoration`
 *               also binds org_kde_kwin_server_decoration_manager, requests client mode 3 times; prints `kdedeco: modes=<n> last=<m> err=<e>`
 *               (the server must send exactly one mode event: a mode event per request starts a request/mode loop with GTK clients)
 *   seat2       bind wl_seat a second time (as Firefox does: GDK and nsWaylandDisplay) and log its events as `kb2 ...` / `ptr2 ...`;
 *               the key 'x' releases the second keyboard + pointer (`seat2 released`)
 *   cursor=N    at every pointer enter: wp_cursor_shape_device_v1.set_shape(enter serial, N)
 *   badcursor=N at every button press: set_shape(serial + 1000, N) (a wrong serial: must change nothing)
 *   hidecursor  at the key z: wl_pointer.set_cursor(last enter serial, NULL surface) = hide the pointer
 *   forms       call WIG_CURSOR for the forms 0..17 and print `forms: form=N r=R errno=E` (17 must be refused)
 *   F1 / F2 / F3  image/png probes (tools/wayland/wlpng.h): native set, native get, copy through a Wayland source
 *   noseat      do not bind the seat (counter-proof: such a client gets no input at all)
 */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <stdio.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <time.h>
#include <poll.h>
#include <errno.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <wayland-client.h>
#include "xdg-shell-client-protocol.h"
#include "viewporter-client-protocol.h"
#include "xdg-decoration-unstable-v1-client-protocol.h"
#include "server-decoration-client-protocol.h"
#include "cursor-shape-v1-client-protocol.h"

/* Long enough for the gate to send keys and a click while locked, also on a loaded host. */
#define LOCK_S 45

#define W 200
#define H 120
#define SYS_OSUM_BUS 1960
#define SYS_OSUM_LOCK 1870
static time_t lock_until, idle_until;
static long idle_a;

static const char *name = "?";
static struct wl_compositor *comp;
static struct wl_shm *shm;
static struct xdg_wm_base *wmbase;
static struct wl_seat *seat;
static struct wl_data_device_manager *ddm;
static struct wl_subcompositor *subcomp;
static int do_sub, do_proto, do_frame;
static struct wp_viewporter *vporter;
static struct zxdg_decoration_manager_v1 *decoman;
static struct wp_cursor_shape_manager_v1 *shapeman;
static struct wp_cursor_shape_device_v1 *shapedev;
static int cursor_shape, bad_cursor_shape, do_forms, hide_cursor;
static uint32_t last_enter_serial;
static struct wl_pointer *main_pointer;
const struct wl_interface zwp_tablet_tool_v2_interface = { "zwp_tablet_tool_v2", 1, 0, NULL, 0, NULL };
static int deco_mode = -1;
static void deco_conf(void *d, struct zxdg_toplevel_decoration_v1 *t, uint32_t mode) { deco_mode = (int)mode; }
static const struct zxdg_toplevel_decoration_v1_listener deco_l = { deco_conf };
static struct org_kde_kwin_server_decoration_manager *kdeman;
static int kde_modes;
static int kde_last = -1;
static void kde_mode(void *d, struct org_kde_kwin_server_decoration *o, uint32_t mode) { kde_modes++; kde_last = (int)mode; }
static const struct org_kde_kwin_server_decoration_listener kde_l = { kde_mode };
static struct wl_data_device *ddev;
static struct wl_display *g_dpy;
static struct wl_surface *surf;
static struct wl_buffer *buf;
static struct wl_data_source *src;
static struct wl_data_offer *cur_offer;
static int configured, done;
static int do_copy, do_paste, do_bad, no_seat, do_seat2, do_dragsrc, do_dragdst, do_dragicon, drag_armed;
static struct wl_seat *seat_two;
static struct wl_keyboard *kb_two;
static struct wl_pointer *ptr_two;
static const char *copy_text = "";
static char offered[8][64];
static int n_offered;
static int did_set;
static uint32_t seat_ver;
static void sysclip(const char *tag);
static void sysclip_get(const char *tag, int wait);

static void say(const char *fmt, ...)
{
    char line[300];
    char out[340];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(line, sizeof line, fmt, ap);
    va_end(ap);
    snprintf(out, sizeof out, "wlin[%s]: %s\n", name, line);
    fputs(out, stdout);
    fflush(stdout);
}

static uint32_t crc32(const unsigned char *p, size_t n)
{
    uint32_t c = 0xFFFFFFFFu;
    size_t i;
    int k;
    for (i = 0; i < n; i++) {
        c ^= p[i];
        for (k = 0; k < 8; k++)
            c = (c >> 1) ^ (0xEDB88320u & (0u - (c & 1)));
    }
    return ~c;
}

#include "wlpng.h"

/* ------------------------------------------------------------ clipboard */
static void src_target(void *d, struct wl_data_source *s, const char *m) { say("dnd source target=%s", m ? m : "none"); }
static void src_send(void *d, struct wl_data_source *s, const char *mime, int32_t fd)
{
    ssize_t w;
    if (!strcmp(mime, PNG_MIME)) {
        png_write(fd);
        return;
    }
    w = write(fd, copy_text, strlen(copy_text));
    close(fd);
    say("source send mime=%s wrote=%ld", mime, (long)w);
}
static void src_cancelled(void *d, struct wl_data_source *s)
{
    say("source cancelled");
    wl_data_source_destroy(s);
    if (s == src)
        src = NULL;
}
static void src_dnd_drop(void *d, struct wl_data_source *s) { say("dnd source drop_performed"); }
static void src_dnd_fin(void *d, struct wl_data_source *s) { say("dnd source finished"); wl_data_source_destroy(s); }
static void src_action(void *d, struct wl_data_source *s, uint32_t a) { say("dnd source action=%u", a); }
static const struct wl_data_source_listener src_l = { src_target, src_send, src_cancelled, src_dnd_drop, src_dnd_fin, src_action };

static void do_set_selection(uint32_t serial)
{
    if (!ddm || !ddev)
        return;
    src = wl_data_device_manager_create_data_source(ddm);
    wl_data_source_add_listener(src, &src_l, NULL);
    wl_data_source_offer(src, "text/plain;charset=utf-8");
    wl_data_source_offer(src, "text/plain");
    wl_data_device_set_selection(ddev, src, serial);
    say("set_selection serial=%u", serial);
    did_set = 1;
}

static void do_set_png_selection(uint32_t serial)
{
    if (!ddm || !ddev)
        return;
    src = wl_data_device_manager_create_data_source(ddm);
    wl_data_source_add_listener(src, &src_l, NULL);
    wl_data_source_offer(src, PNG_MIME);
    wl_data_device_set_selection(ddev, src, serial);
    say("set_selection png serial=%u", serial);
}

/* receive `mime` of an offer through a pipe, read without blocking for 3 s; the length, or -1 without a pipe */
static int offer_text(struct wl_data_offer *o, const char *mime, char *text, size_t cap)
{
    int fds[2], got = 0;
    time_t t0;
    if (pipe(fds) < 0)
        return -1;
    wl_data_offer_receive(o, mime, fds[1]);
    close(fds[1]);
    wl_display_flush(g_dpy);
    t0 = time(NULL);
    fcntl(fds[0], F_SETFL, O_NONBLOCK);
    for (;;) {
        ssize_t n = read(fds[0], text + got, cap - 1 - got);
        if (n > 0) {
            got += n;
        } else if (n == 0) {
            break;
        } else if (errno != EAGAIN) {
            break;
        }
        if (time(NULL) - t0 >= 3)
            break;
        wl_display_flush(g_dpy); /* our own request must really go out */
        usleep(20000);
    }
    close(fds[0]);
    text[got] = 0;
    return got;
}

static void off_offer(void *d, struct wl_data_offer *o, const char *mime)
{
    if (n_offered < 8) {
        snprintf(offered[n_offered], 64, "%s", mime);
        n_offered++;
    }
    say("offer mime=%s", mime);
}
static void off_src_actions(void *d, struct wl_data_offer *o, uint32_t a) { say("dnd offer source_actions=%u", a); }
static void off_action(void *d, struct wl_data_offer *o, uint32_t a) { say("dnd offer action=%u", a); }
static const struct wl_data_offer_listener off_l = { off_offer, off_src_actions, off_action };

static void dd_data_offer(void *d, struct wl_data_device *dev, struct wl_data_offer *o)
{
    n_offered = 0;
    cur_offer = o;
    wl_data_offer_add_listener(o, &off_l, NULL);
    say("data_offer");
}
static void dd_enter(void *d, struct wl_data_device *dev, uint32_t s, struct wl_surface *sf, wl_fixed_t x, wl_fixed_t y, struct wl_data_offer *o)
{
    say("dnd enter surface=%s x=%d y=%d offers=%d", sf == surf ? "ours" : "other", wl_fixed_to_int(x), wl_fixed_to_int(y), n_offered);
    if (!do_dragdst || !o)
        return;
    wl_data_offer_accept(o, s, "text/plain;charset=utf-8");
    wl_data_offer_set_actions(o, WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY | WL_DATA_DEVICE_MANAGER_DND_ACTION_MOVE,
                              WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY);
}
static void dd_leave(void *d, struct wl_data_device *dev) { say("dnd leave"); }
static void dd_motion(void *d, struct wl_data_device *dev, uint32_t t, wl_fixed_t x, wl_fixed_t y)
{
    say("dnd motion x=%d y=%d", wl_fixed_to_int(x), wl_fixed_to_int(y));
}
static void dd_drop(void *d, struct wl_data_device *dev)
{
    char text[256];
    int got;
    say("dnd drop");
    if (!do_dragdst || !cur_offer)
        return;
    got = offer_text(cur_offer, "text/plain;charset=utf-8", text, sizeof text);
    say("dnd text=%s", got < 0 ? "(no pipe)" : text);
    wl_data_offer_finish(cur_offer);
}
static void dd_selection(void *d, struct wl_data_device *dev, struct wl_data_offer *o)
{
    int i, have = 0, got = 0;
    char text[256];
    if (!o) {
        say("selection=none");
        return;
    }
    say("selection offers=%d", n_offered);
    if (!do_paste)
        return;
    if (png_offered_in(offered, n_offered)) {
        png_receive(o);
        return;
    }
    for (i = 0; i < n_offered; i++)
        if (!strcmp(offered[i], "text/plain;charset=utf-8"))
            have = 1;
    if (!have) {
        say("paste=no text type");
        return;
    }
    got = offer_text(o, "text/plain;charset=utf-8", text, sizeof text);
    if (got < 0) {
        say("paste=no pipe");
        return;
    }
    say("paste=%s", text);
    sysclip_get("sysclip", 1);
}
static const struct wl_data_device_listener dd_l = { dd_data_offer, dd_enter, dd_leave, dd_motion, dd_drop, dd_selection };

/* ------------------------------------------------------------- keyboard */
static void kb_keymap(void *d, struct wl_keyboard *k, uint32_t fmt, int32_t fd, uint32_t size)
{
    char head[16] = "";
    uint32_t crc = 0;
    if (fmt == 1 && size > 0) {
        void *p = mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0);
        if (p != MAP_FAILED) {
            memcpy(head, p, 10);
            head[10] = 0;
            /* the protocol counts the closing zero in the size */
            crc = crc32(p, size - 1);
            munmap(p, size);
        } else {
            strcpy(head, "MMAP-FAILED");
        }
    }
    say("keymap fmt=%u size=%u crc=0x%08x head=%s", fmt, size, crc, head);
    close(fd);
}
static void kb_enter(void *d, struct wl_keyboard *k, uint32_t s, struct wl_surface *sf, struct wl_array *keys)
{
    say("kb enter serial=%u surface=%s keys=%u", s, sf == surf ? "ours" : "other", (unsigned)keys->size);
}
static void kb_leave(void *d, struct wl_keyboard *k, uint32_t s, struct wl_surface *sf)
{
    say("kb leave serial=%u surface=%s", s, sf == surf ? "ours" : "other");
}
static void sysclip(const char *tag)
{
    sysclip_get(tag, 0);
}

static void sysclip_get(const char *tag, int wait)
{
    char buf[256];
    uint64_t meta[6];
    long n, first, foreign = 0, fills0 = 0;
    int tries = 0;
    memset(buf, 0, sizeof buf);
    if (wait) {
        foreign = syscall(SYS_OSUM_BUS, 14, buf, 3, 0, 0, 0);
        fills0 = (long)syscall(SYS_OSUM_BUS, 22, 0x68, 0, 0, 0, 0);
        say("%s foreignfill=%ld fills0=%ld", tag, foreign, fills0);
    }
    n = syscall(SYS_OSUM_BUS, 11, 0, buf, 192, meta, 0);
    first = n;
    while (wait && n <= 0 && tries < 100) {
        usleep(20000);
        n = syscall(SYS_OSUM_BUS, 11, 0, buf, 192, meta, 0);
        tries++;
    }
    if (wait)
        say("%s first=%ld tries=%d offers=%ld fills=%ld", tag, first, tries,
            (long)syscall(SYS_OSUM_BUS, 22, 0x60, 0, 0, 0, 0), (long)syscall(SYS_OSUM_BUS, 22, 0x68, 0, 0, 0, 0));
    if (n > 0)
        say("%s=%s", tag, buf);
    else
        say("%s=<none>", tag);
}

static void kb_key(void *d, struct wl_keyboard *k, uint32_t s, uint32_t t, uint32_t key, uint32_t st)
{
    say("key serial=%u key=%u state=%u", s, key, st);
    if (st == 1 && key == 44 && hide_cursor && main_pointer) { /* z */
        wl_pointer_set_cursor(main_pointer, last_enter_serial, NULL, 0, 0);
        say("cursor: set_cursor serial=%u with no surface (hide)", last_enter_serial);
    }
    if (st == 1 && key == 32 && do_dragsrc) { /* the D key arms the drag of the next button press */
        drag_armed = 1;
        say("dnd armed");
    }
    if (st == 1 && key == 45 && kb_two) {
        wl_keyboard_release(kb_two);
        wl_pointer_release(ptr_two);
        kb_two = NULL;
        ptr_two = NULL;
        say("seat2 released");
    }
    if (st == 1 && key == 59) /* F1: a NATIVE image copy (bus system call) */
        png_native_set();
    if (st == 1 && key == 60) /* F2: a NATIVE image paste: what image the system clipboard holds */
        png_native_get();
    if (st == 1 && key == 61 && ddm && ddev) /* F3: copy the image through Wayland (a source that offers image/png only) */
        do_set_png_selection(s);
    if (st == 1 && key == 67) { /* F9: a NATIVE copy: the system clipboard is set by this process through the bus system call */
        const char *txt = "native-says-hi";
        long r = syscall(SYS_OSUM_BUS, 10, 1, txt, (long)strlen(txt), 0, 0);
        say("native clip_set r=%ld", r);
    }
    if (st == 1 && key == 68) { /* F10: lock the screen for LOCK_S seconds (op 1 locks, op 4 makes this program the locker so that it can unlock) */
        long r = syscall(SYS_OSUM_LOCK, 1, 0, 0);
        long r4 = syscall(SYS_OSUM_LOCK, 4, 0, 0);
        lock_until = time(NULL) + LOCK_S;
        say("lock on r=%ld locker=%ld", r, r4);
    }
    if (st == 1 && key == 66 && ddm && ddev) /* F8: copy again */
        do_set_selection(s);
    if (st == 1 && key == 64) { /* F6: die at once, without a word to the compositor: no destroy, no disconnect */
        say("exit now");
        _exit(3);
    }
    if (st == 1 && key == 62) { /* F4: die by a fault (the process is killed by SIGSEGV) */
        say("crash now");
        *(volatile int *)0 = 1;
    }
    if (st == 1 && key == 63) { /* F5: count the system calls of the whole system over the next 5 s (nobody touching anything) */
        idle_a = syscall(1002, 10, 0, 0);
        idle_until = time(NULL) + 5;
    }
    if (st == 1 && key == 65)   /* F7: show what the system clipboard holds */
        sysclip("sysclip");
    if (st == 1 && !did_set && key < 60) {
        if (do_bad)
            do_set_selection(s + 5000); /* a serial this client was never given */
        else if (do_copy)
            do_set_selection(s);
    }
}
static void kb_mods(void *d, struct wl_keyboard *k, uint32_t s, uint32_t a, uint32_t b, uint32_t c, uint32_t g)
{
    say("mods serial=%u depressed=%u latched=%u locked=%u group=%u", s, a, b, c, g);
}
static void kb_repeat(void *d, struct wl_keyboard *k, int32_t rate, int32_t delay)
{
    say("repeat rate=%d delay=%d", rate, delay);
}
static const struct wl_keyboard_listener kb_l = { kb_keymap, kb_enter, kb_leave, kb_key, kb_mods, kb_repeat };

/* -------------------------------------------------------------- pointer */
static void p_enter(void *d, struct wl_pointer *p, uint32_t s, struct wl_surface *sf, wl_fixed_t x, wl_fixed_t y)
{
    say("ptr enter serial=%u surface=%s x=%d y=%d", s, sf == surf ? "ours" : "other", wl_fixed_to_int(x), wl_fixed_to_int(y));
    if (cursor_shape && shapedev) {
        wp_cursor_shape_device_v1_set_shape(shapedev, s, cursor_shape);
        say("cursor: set_shape serial=%u shape=%d", s, cursor_shape);
    }
    last_enter_serial = s;
}
static void p_leave(void *d, struct wl_pointer *p, uint32_t s, struct wl_surface *sf)
{
    say("ptr leave serial=%u", s);
}
static long now_ms(void);
/* How far an event time lies ahead of this client's CLOCK_MONOTONIC (Firefox wraps such stamps to ~49 days ago). */
static int ahead_ms(uint32_t t) { return (int)(int32_t)(t - (uint32_t)now_ms()); }
static void p_motion(void *d, struct wl_pointer *p, uint32_t t, wl_fixed_t x, wl_fixed_t y)
{
    say("ptr motion x=%d y=%d", wl_fixed_to_int(x), wl_fixed_to_int(y));
}
#include "wlicon.h"

static void start_text_drag(uint32_t serial)
{
    struct wl_surface *icon = do_dragicon ? make_drag_icon() : NULL;
    struct wl_data_source *ds = wl_data_device_manager_create_data_source(ddm);
    wl_data_source_add_listener(ds, &src_l, NULL);
    wl_data_source_offer(ds, "text/plain;charset=utf-8");
    wl_data_source_set_actions(ds, WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY | WL_DATA_DEVICE_MANAGER_DND_ACTION_MOVE);
    wl_data_device_start_drag(ddev, ds, surf, icon, serial);
    if (icon)
        show_drag_icon(icon);
    say("dnd start_drag serial=%u icon=%d", serial, icon != NULL);
}
static void p_button(void *d, struct wl_pointer *p, uint32_t s, uint32_t t, uint32_t b, uint32_t st)
{
    say("ptr button serial=%u button=%u state=%u ahead=%d", s, b, st, ahead_ms(t));
    if (drag_armed && st == 1) {
        drag_armed = 0;
        start_text_drag(s);
    }
    if (bad_cursor_shape && shapedev && st == 1) {
        wp_cursor_shape_device_v1_set_shape(shapedev, s + 1000, bad_cursor_shape);
        say("cursor: set_shape with a wrong serial shape=%d", bad_cursor_shape);
    }
}
static void p_axis(void *d, struct wl_pointer *p, uint32_t t, uint32_t a, wl_fixed_t v)
{
    say("ptr axis axis=%u value=%d ahead=%d", a, wl_fixed_to_int(v), ahead_ms(t));
}
static void p_frame(void *d, struct wl_pointer *p) { say("ptr frame"); }
static void p_axis_source(void *d, struct wl_pointer *p, uint32_t s) {}
static void p_axis_stop(void *d, struct wl_pointer *p, uint32_t t, uint32_t a) {}
static void p_axis_discrete(void *d, struct wl_pointer *p, uint32_t a, int32_t v) {}
static const struct wl_pointer_listener p_l = { p_enter, p_leave, p_motion, p_button, p_axis, p_frame, p_axis_source, p_axis_stop, p_axis_discrete };

/* ------------------------------------------------------ second seat binding */
static void kb2_keymap(void *d, struct wl_keyboard *k, uint32_t fmt, int32_t fd, uint32_t size) { say("kb2 map fmt=%u size=%u", fmt, size); close(fd); }
static void kb2_enter(void *d, struct wl_keyboard *k, uint32_t s, struct wl_surface *sf, struct wl_array *keys)
{
    say("kb2 enter serial=%u surface=%s", s, sf == surf ? "ours" : "other");
}
static void kb2_leave(void *d, struct wl_keyboard *k, uint32_t s, struct wl_surface *sf) { say("kb2 leave serial=%u", s); }
static void kb2_key(void *d, struct wl_keyboard *k, uint32_t s, uint32_t t, uint32_t key, uint32_t st)
{
    say("kb2 key serial=%u key=%u state=%u", s, key, st);
}
static void kb2_mods(void *d, struct wl_keyboard *k, uint32_t s, uint32_t a, uint32_t b, uint32_t c, uint32_t g) {}
static void kb2_repeat(void *d, struct wl_keyboard *k, int32_t rate, int32_t delay) {}
static const struct wl_keyboard_listener kb2_l = { kb2_keymap, kb2_enter, kb2_leave, kb2_key, kb2_mods, kb2_repeat };
static void p2_enter(void *d, struct wl_pointer *p, uint32_t s, struct wl_surface *sf, wl_fixed_t x, wl_fixed_t y)
{
    say("ptr2 enter serial=%u x=%d y=%d", s, wl_fixed_to_int(x), wl_fixed_to_int(y));
}
static void p2_leave(void *d, struct wl_pointer *p, uint32_t s, struct wl_surface *sf) { say("ptr2 leave serial=%u", s); }
static void p2_motion(void *d, struct wl_pointer *p, uint32_t t, wl_fixed_t x, wl_fixed_t y)
{
    say("ptr2 motion x=%d y=%d", wl_fixed_to_int(x), wl_fixed_to_int(y));
}
static void p2_button(void *d, struct wl_pointer *p, uint32_t s, uint32_t t, uint32_t b, uint32_t st)
{
    say("ptr2 button button=%u state=%u", b, st);
}
static void p2_axis(void *d, struct wl_pointer *p, uint32_t t, uint32_t a, wl_fixed_t v)
{
    say("ptr2 axis axis=%u value=%d", a, wl_fixed_to_int(v));
}
static void p2_frame(void *d, struct wl_pointer *p) { say("ptr2 frame"); }
static void p2_axis_source(void *d, struct wl_pointer *p, uint32_t s) {}
static void p2_axis_stop(void *d, struct wl_pointer *p, uint32_t t, uint32_t a) {}
static void p2_axis_discrete(void *d, struct wl_pointer *p, uint32_t a, int32_t v) {}
static const struct wl_pointer_listener p2_l = { p2_enter, p2_leave, p2_motion, p2_button, p2_axis, p2_frame, p2_axis_source, p2_axis_stop, p2_axis_discrete };
static void bind_second_seat(struct wl_registry *r, uint32_t n)
{
    seat_two = wl_registry_bind(r, n, &wl_seat_interface, seat_ver);
    kb_two = wl_seat_get_keyboard(seat_two);
    wl_keyboard_add_listener(kb_two, &kb2_l, NULL);
    ptr_two = wl_seat_get_pointer(seat_two);
    wl_pointer_add_listener(ptr_two, &p2_l, NULL);
    say("seat2 bound");
}

/* ----------------------------------------------------------------- seat */
static void seat_caps(void *d, struct wl_seat *s, uint32_t caps)
{
    if (caps & WL_SEAT_CAPABILITY_KEYBOARD)
        wl_keyboard_add_listener(wl_seat_get_keyboard(s), &kb_l, NULL);
    if (caps & WL_SEAT_CAPABILITY_POINTER) {
        struct wl_pointer *pt = wl_seat_get_pointer(s);
        wl_pointer_add_listener(pt, &p_l, NULL);
        main_pointer = pt;
        if (shapeman && !shapedev)
            shapedev = wp_cursor_shape_manager_v1_get_pointer(shapeman, pt);
    }
    if (ddm && !ddev) {
        ddev = wl_data_device_manager_get_data_device(ddm, s);
        wl_data_device_add_listener(ddev, &dd_l, NULL);
    }
    say("seat caps=%u version=%u", caps, seat_ver);
}
static void seat_name(void *d, struct wl_seat *s, const char *n) { say("seat name=%s", n); }
static const struct wl_seat_listener seat_l = { seat_caps, seat_name };

/* ------------------------------------------------------------ xdg-shell */
static void ping(void *d, struct xdg_wm_base *b, uint32_t serial) { xdg_wm_base_pong(b, serial); }
static const struct xdg_wm_base_listener wm_l = { ping };
static void xs_conf(void *d, struct xdg_surface *xs, uint32_t serial)
{
    xdg_surface_ack_configure(xs, serial);
    configured = 1;
}
static const struct xdg_surface_listener xs_l = { xs_conf };
static void tl_conf(void *d, struct xdg_toplevel *t, int32_t w, int32_t h, struct wl_array *st) {}
static void tl_close(void *d, struct xdg_toplevel *t)
{
    say("close");
    done = 1;
}
static const struct xdg_toplevel_listener tl_l = { tl_conf, tl_close };

static void reg_global(void *d, struct wl_registry *r, uint32_t n, const char *iface, uint32_t v)
{
    if (!strcmp(iface, "wl_compositor"))
        comp = wl_registry_bind(r, n, &wl_compositor_interface, 1);
    else if (!strcmp(iface, "wl_shm"))
        shm = wl_registry_bind(r, n, &wl_shm_interface, 1);
    else if (!strcmp(iface, "xdg_wm_base"))
        wmbase = wl_registry_bind(r, n, &xdg_wm_base_interface, 1);
    else if (!strcmp(iface, "wl_subcompositor"))
        subcomp = wl_registry_bind(r, n, &wl_subcompositor_interface, 1);
    else if (!strcmp(iface, "wp_viewporter"))
        vporter = wl_registry_bind(r, n, &wp_viewporter_interface, 1);
    else if (!strcmp(iface, "zxdg_decoration_manager_v1"))
        decoman = wl_registry_bind(r, n, &zxdg_decoration_manager_v1_interface, 1);
    else if (!strcmp(iface, "org_kde_kwin_server_decoration_manager"))
        kdeman = wl_registry_bind(r, n, &org_kde_kwin_server_decoration_manager_interface, 1);
    else if (!strcmp(iface, "wp_cursor_shape_manager_v1"))
        shapeman = wl_registry_bind(r, n, &wp_cursor_shape_manager_v1_interface, 1);
    else if (!strcmp(iface, "wl_data_device_manager"))
        ddm = wl_registry_bind(r, n, &wl_data_device_manager_interface, v < 3 ? v : 3);
    else if (!strcmp(iface, "wl_seat") && !no_seat) {
        seat_ver = v < 5 ? v : 5;
        seat = wl_registry_bind(r, n, &wl_seat_interface, seat_ver);
        wl_seat_add_listener(seat, &seat_l, NULL);
        if (do_seat2)
            bind_second_seat(r, n);
    }
}
static void reg_remove(void *d, struct wl_registry *r, uint32_t n) {}
static const struct wl_registry_listener reg_l = { reg_global, reg_remove };

/* a w x h buffer of one colour */
static struct wl_buffer *make_solid(int w, int h, uint32_t colour)
{
    int stride = w * 4, size = stride * h, i;
    int fd = syscall(SYS_memfd_create, "wlsub", 0);
    uint32_t *px;
    struct wl_shm_pool *pool;
    struct wl_buffer *b;
    if (fd < 0 || ftruncate(fd, size) < 0)
        return NULL;
    px = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (px == MAP_FAILED)
        return NULL;
    for (i = 0; i < w * h; i++)
        px[i] = colour;
    pool = wl_shm_create_pool(shm, fd, size);
    b = wl_shm_pool_create_buffer(pool, 0, w, h, stride, WL_SHM_FORMAT_ARGB8888);
    wl_shm_pool_destroy(pool);
    close(fd);
    return b;
}

static void make_subs(struct wl_display *dpy)
{
    struct wl_surface *s1, *s2;
    struct wl_subsurface *ss1, *ss2;
    struct wl_buffer *b1, *b2;
    if (!subcomp) {
        say("sub: no wl_subcompositor");
        return;
    }
    s1 = wl_compositor_create_surface(comp);
    s2 = wl_compositor_create_surface(comp);
    ss1 = wl_subcompositor_get_subsurface(subcomp, s1, surf);
    ss2 = wl_subcompositor_get_subsurface(subcomp, s2, surf);
    wl_subsurface_set_position(ss1, 150, 70);
    wl_subsurface_set_position(ss2, -8, -8);
    wl_subsurface_set_desync(ss1);
    wl_subsurface_place_above(ss1, surf);
    b1 = make_solid(16, 16, 0xFFFF00FF);
    b2 = make_solid(16, 16, 0xFF00FF00);
    if (!b1 || !b2) {
        say("sub: no buffer");
        return;
    }
    wl_surface_attach(s1, b1, 0, 0);
    wl_surface_commit(s1);
    wl_surface_attach(s2, b2, 0, 0);
    wl_surface_commit(s2);
    /* the parent commits again: its own pixels land first, the children are painted on top again */
    wl_surface_attach(surf, buf, 0, 0);
    wl_surface_damage(surf, 0, 0, W, H);
    wl_surface_commit(surf);
    if (wl_display_roundtrip(dpy) < 0)
        say("sub: protocol error %d", wl_display_get_error(dpy));
    else
        say("sub: up");
}

static struct wl_buffer *make_buffer(void)
{
    int stride = W * 4, size = stride * H, i;
    int fd = syscall(SYS_memfd_create, "wlin", 0);
    uint32_t *px;
    struct wl_shm_pool *pool;
    struct wl_buffer *b;
    if (fd < 0 || ftruncate(fd, size) < 0)
        return NULL;
    px = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (px == MAP_FAILED)
        return NULL;
    for (i = 0; i < W * H; i++)
        px[i] = (i / W) < 24 ? 0xFF2D6CDF : 0xFFF2F2F2;
    pool = wl_shm_create_pool(shm, fd, size);
    b = wl_shm_pool_create_buffer(pool, 0, W, H, stride, WL_SHM_FORMAT_XRGB8888);
    wl_shm_pool_destroy(pool);
    close(fd);
    return b;
}

static int frame_done;
static void frame_cb(void *d, struct wl_callback *cb, uint32_t t)
{
    frame_done++;
    wl_callback_destroy(cb);
}
static const struct wl_callback_listener frame_l = { frame_cb };

static long now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

static void pump_ms(struct wl_display *dpy, long ms)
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

static void run_frame(struct wl_display *dpy)
{
    long t0;
    int n = 0;
    struct wl_callback *cb = wl_surface_frame(surf);
    wl_callback_add_listener(cb, &frame_l, NULL);
    pump_ms(dpy, 500);
    say("frame: before-commit done=%d", frame_done);
    wl_surface_damage(surf, 0, 0, W, H);
    wl_surface_commit(surf);
    pump_ms(dpy, 1000);
    say("frame: after-commit done=%d", frame_done);
    t0 = now_ms();
    while (now_ms() - t0 < 2000) {
        int before = frame_done;
        cb = wl_surface_frame(surf);
        wl_callback_add_listener(cb, &frame_l, NULL);
        wl_surface_damage(surf, 0, 0, W, H);
        wl_surface_commit(surf);
        while (frame_done == before && now_ms() - t0 < 2000)
            pump_ms(dpy, 5);
        n++;
    }
    say("frame: loop cycles=%d done=%d in 2000 ms", n, frame_done);
}

#define WIG_CURSOR 1806
#define FORM_COUNT 17
static void run_forms(void)
{
    long r;
    int form;
    for (form = 0; form <= FORM_COUNT; form++) {
        errno = 0;
        r = syscall(WIG_CURSOR, (long)form, 0L, 0L);
        say("forms: form=%d r=%ld errno=%d", form, r, errno);
    }
    syscall(WIG_CURSOR, 0L, 0L, 0L);
}

int main(int argc, char **argv)
{
    const char *sock = argc > 1 ? argv[1] : "/tmp/wayland-0";
    int secs = argc > 2 ? atoi(argv[2]) : 60;
    struct wl_display *dpy;
    struct xdg_surface *xs;
    struct xdg_toplevel *tl;
    time_t t0 = time(NULL);
    int i;

    if (argc > 3)
        name = argv[3];
    for (i = 4; i < argc; i++) {
        if (!strncmp(argv[i], "copy=", 5)) {
            do_copy = 1;
            copy_text = argv[i] + 5;
        } else if (!strncmp(argv[i], "dragtext=", 9)) {
            copy_text = argv[i] + 9;
        } else if (!strcmp(argv[i], "dragsrc")) {
            do_dragsrc = 1;
        } else if (!strcmp(argv[i], "dragicon")) {
            do_dragicon = 1;
        } else if (!strcmp(argv[i], "dragdst")) {
            do_dragdst = 1;
        } else if (!strcmp(argv[i], "paste")) {
            do_paste = 1;
        } else if (!strcmp(argv[i], "badserial")) {
            do_bad = 1;
        } else if (!strcmp(argv[i], "sub")) {
            do_sub = 1;
        } else if (!strcmp(argv[i], "proto")) {
            do_proto = 1;
        } else if (!strcmp(argv[i], "frame")) {
            do_frame = 1;
        } else if (!strcmp(argv[i], "seat2")) {
            do_seat2 = 1;
        } else if (!strcmp(argv[i], "forms")) {
            do_forms = 1;
        } else if (!strncmp(argv[i], "cursor=", 7)) {
            cursor_shape = atoi(argv[i] + 7);
        } else if (!strcmp(argv[i], "hidecursor")) {
            hide_cursor = 1;
        } else if (!strncmp(argv[i], "badcursor=", 10)) {
            bad_cursor_shape = atoi(argv[i] + 10);
        } else if (!strcmp(argv[i], "noseat")) {
            no_seat = 1;
        }
    }
    say("start");
    dpy = wl_display_connect(sock);
    g_dpy = dpy;
    if (!dpy) {
        say("no display");
        return 1;
    }
    wl_registry_add_listener(wl_display_get_registry(dpy), &reg_l, NULL);
    wl_display_roundtrip(dpy);
    if (!comp || !shm || !wmbase || (!seat && !no_seat)) {
        say("globals missing");
        return 1;
    }
    xdg_wm_base_add_listener(wmbase, &wm_l, NULL);
    surf = wl_compositor_create_surface(comp);
    xs = xdg_wm_base_get_xdg_surface(wmbase, surf);
    xdg_surface_add_listener(xs, &xs_l, NULL);
    tl = xdg_surface_get_toplevel(xs);
    xdg_toplevel_add_listener(tl, &tl_l, NULL);
    xdg_toplevel_set_title(tl, name);
    xdg_toplevel_set_app_id(tl, "wlin");
    if (do_proto && decoman) {
        struct zxdg_toplevel_decoration_v1 *dc = zxdg_decoration_manager_v1_get_toplevel_decoration(decoman, tl);
        zxdg_toplevel_decoration_v1_add_listener(dc, &deco_l, NULL);
        zxdg_toplevel_decoration_v1_set_mode(dc, ZXDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE);
    }
    wl_surface_commit(surf);
    while (!configured && wl_display_dispatch(dpy) != -1)
        ;
    buf = make_buffer();
    if (!buf) {
        say("no buffer");
        return 1;
    }
    wl_surface_attach(surf, buf, 0, 0);
    wl_surface_damage(surf, 0, 0, W, H);
    wl_surface_commit(surf);
    wl_display_roundtrip(dpy);
    say("window up %dx%d", W, H);
    if (do_forms)
        run_forms();
    if (do_sub)
        make_subs(dpy);
    if (do_frame)
        run_frame(dpy);
    if (do_proto) {
        if (!vporter || !decoman) {
            say("proto: no viewporter/decoration");
        } else {
            struct wp_viewport *vp = wp_viewporter_get_viewport(vporter, surf);
            wp_viewport_set_destination(vp, W, H);
            wp_viewport_set_source(vp, wl_fixed_from_int(0), wl_fixed_from_int(0), wl_fixed_from_int(W), wl_fixed_from_int(H));
            wl_surface_commit(surf);
            if (wl_display_roundtrip(dpy) < 0)
                say("proto: protocol error %d", wl_display_get_error(dpy));
            else
                say("proto: viewport ok deco-mode=%d", deco_mode);
            wp_viewport_destroy(vp);
        }
        if (kdeman) {
            int k;
            struct org_kde_kwin_server_decoration *kd = org_kde_kwin_server_decoration_manager_create(kdeman, surf);
            org_kde_kwin_server_decoration_add_listener(kd, &kde_l, NULL);
            wl_display_roundtrip(dpy);
            for (k = 0; k < 3; k++) {
                org_kde_kwin_server_decoration_request_mode(kd, ORG_KDE_KWIN_SERVER_DECORATION_MODE_CLIENT);
                wl_display_roundtrip(dpy);
            }
            say("kdedeco: modes=%d last=%d err=%d", kde_modes, kde_last, wl_display_get_error(dpy));
        } else {
            say("kdedeco: no manager");
        }
    }
    while (!done && time(NULL) - t0 < secs) {
        struct pollfd pfd;
        while (wl_display_prepare_read(dpy) != 0)
            wl_display_dispatch_pending(dpy);
        wl_display_flush(dpy);
        pfd.fd = wl_display_get_fd(dpy);
        pfd.events = POLLIN;
        if (poll(&pfd, 1, 50) > 0)
            wl_display_read_events(dpy);
        else
            wl_display_cancel_read(dpy);
        if (wl_display_dispatch_pending(dpy) < 0)
            break;
        if (idle_until && time(NULL) >= idle_until) {
            long b = syscall(1002, 10, 0, 0);
            say("idle syscalls=%ld in 5 s", b - idle_a);
            idle_until = 0;
        }
        if (lock_until && time(NULL) >= lock_until) {
            long r = syscall(SYS_OSUM_LOCK, 2, 0, 0);
            lock_until = 0;
            say("lock off r=%ld", r);
        }
    }
    say("end");
    wl_display_disconnect(dpy);
    return 0;
}
