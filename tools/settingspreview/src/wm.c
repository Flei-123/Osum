// SPDX-License-Identifier: GPL-2.0-only
// Fake window server: one window, painted by the guest into a shared memfd, dumped as PPM once the guest is idle.
// Numbers follow kernel/sys/sys/sxnumwm.fi and sxnumwinfo.fi.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#include "emu.h"
#include "pointer.h"

enum {
    WIG_BLIT = 1800, WIG_CLIPSET = 1803, WIG_CLIPGET = 1804, WIG_SCREEN = 1805,
    WM_CREATE = 2100, WM_EVENT = 2103, WM_INFO = 2104, WM_FLUSH = 2105, WM_CLOSE = 2107, WM_STATE = 2109,
    WM_LIST = 2110, WM_SIZE = 2113, WM_APP = 2116, WM_SETBUF = 2140, WM_DAMAGE = 2141, WM_TITLE = 2145,
};
enum { WS_W = 0, WS_H = 1, WS_CLIPLEN = 5, WS_SCALE = 6, WS_HEADS = 7, WS_HEAD = 8, WS_STARTHEAD = 9, WS_DISPMODE = 10, WS_SCALEPCT = 15, WS_RECPCT = 16 };
enum {
    WI_W = 0, WI_H = 1, WI_X = 2, WI_Y = 3, WI_ID = 4, WI_EVENTS = 5, WI_FOCUS = 8, WI_LAYER = 9, WI_WORKX = 11, WI_WORKY = 12,
    WI_WORKW = 13, WI_WORKH = 14, WI_SHARED = 30, WI_SCALEPCT = 31,
};

#define TASKBAR_HEIGHT 40 // /etc/taskbar.conf height=40 (see fixture.sh), scaled with the screen
#define WIN_HANDLE 7
#define WIN_ID 1
#define BYTES_PER_PIXEL 4
#define DEFAULT_SETTLE_MS 600
#define DEFAULT_TIMEOUT_MS 20000
#define DEFAULT_BUSY_CAP_MS 2000 // a page that repaints forever is shot this long after its first paint

static struct {
    int open;
    int x, y, w, h;
    int fd;
    uint8_t *buf;
    uint8_t *own; // blitted copy when the guest does not paint into a shared memfd
    size_t buf_bytes;
    uint64_t damage_count;
    uint64_t first_damage_ms;
    uint64_t last_damage_ms;
} win;

static int out_dir_fd = -1;
static const char *out_name = "shot.ppm";
static uint64_t settle_ms = DEFAULT_SETTLE_MS, timeout_ms = DEFAULT_TIMEOUT_MS, busy_cap_ms = DEFAULT_BUSY_CAP_MS, start_ms;

static uint64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static long env_long(const char *name, long fallback) {
    const char *v = getenv(name);
    return v && *v ? atol(v) : fallback;
}

void wm_init(void) {
    const char *dir = getenv("OSUMRUN_OUTDIR");
    if (dir) out_dir_fd = open(dir, O_RDONLY | O_DIRECTORY);
    if (getenv("OSUMRUN_OUT")) out_name = getenv("OSUMRUN_OUT");
    settle_ms = env_long("OSUMRUN_SETTLE_MS", DEFAULT_SETTLE_MS);
    timeout_ms = env_long("OSUMRUN_TIMEOUT_MS", DEFAULT_TIMEOUT_MS);
    busy_cap_ms = env_long("OSUMRUN_BUSY_CAP_MS", DEFAULT_BUSY_CAP_MS);
    start_ms = now_ms();
    pointer_init();
}

// Writes the window buffer as a binary PPM (the guest's pixels are B, G, R, X in memory).
// OSUMRUN_ALPHA=1: the window's own pixels with their alpha as a PAM picture (a popup is glass, tools/panelpreview lays it on a wallpaper).
static int dump_pam(int fd) {
    char head[96];
    int hn = snprintf(head, sizeof head, "P7\nWIDTH %d\nHEIGHT %d\nDEPTH 4\nMAXVAL 255\nTUPLTYPE BGR_ALPHA\nENDHDR\n", win.w, win.h);
    ssize_t bytes = (ssize_t)win.w * win.h * BYTES_PER_PIXEL;
    return write(fd, head, hn) == hn && write(fd, win.buf, bytes) == bytes ? 0 : -1;
}

static int dump_ppm(void) {
    if (!win.buf || out_dir_fd < 0) return -1;
    int fd = openat(out_dir_fd, out_name, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) return -1;
    if (getenv("OSUMRUN_ALPHA")) {
        int failed = dump_pam(fd);
        close(fd);
        return failed;
    }
    char head[64];
    int hn = snprintf(head, sizeof head, "P6\n%d %d\n255\n", win.w, win.h);
    size_t rgb_bytes = (size_t)win.w * win.h * 3;
    uint8_t *rgb = malloc(rgb_bytes);
    for (size_t i = 0; i < (size_t)win.w * win.h; i++) {
        const uint8_t *p = win.buf + i * BYTES_PER_PIXEL;
        rgb[i * 3] = p[2];
        rgb[i * 3 + 1] = p[1];
        rgb[i * 3 + 2] = p[0];
    }
    int ok = write(fd, head, hn) == hn && write(fd, rgb, rgb_bytes) == (ssize_t)rgb_bytes;
    close(fd);
    free(rgb);
    return ok ? 0 : -1;
}

static void note_damage(void) {
    win.last_damage_ms = now_ms();
    if (win.damage_count++ == 0) win.first_damage_ms = win.last_damage_ms;
}

static void finish(int code) {
    if (dump_ppm() != 0) {
        emu_log("osumrun: could not write the picture\n");
        code = code ? code : 4;
    }
    syscall(SYS_exit_group, code);
}

static int quiet(uint64_t now) {
    return win.damage_count > 0 && now - win.last_damage_ms >= settle_ms;
}

// The script starts on a finished page and then keeps its own pace; the picture is taken after its last step.
static int pointer_event(uint64_t *event) {
    static int started;
    uint64_t now = now_ms();
    started |= quiet(now);
    if (!started || !pointer_next(now, event)) return 0;
    if (emu_trace) emu_log("osumrun: pointer type=%llu at=%#llx\n", (unsigned long long)event[0], (unsigned long long)event[1]);
    win.first_damage_ms = win.last_damage_ms = now;
    return 1;
}

// A window that was only just opened or cleared is one colour: not yet a picture.
static int has_picture(void) {
    if (!win.buf) return 0;
    for (size_t i = 1; i < (size_t)win.w * win.h; i++)
        if (memcmp(win.buf, win.buf + i * BYTES_PER_PIXEL, BYTES_PER_PIXEL) != 0) return 1;
    return 0;
}

// Called on every event poll: the guest loops there, so this is where "painted and quiet" is noticed.
static void check_idle(void) {
    uint64_t now = now_ms();
    if (pointer_pending() && now - start_ms < timeout_ms) return;
    if (quiet(now)) finish(0);
    if (win.damage_count > 0 && now - win.first_damage_ms >= busy_cap_ms) {
        emu_log("osumrun: page keeps repainting; picture taken after %llu ms\n", (unsigned long long)busy_cap_ms);
        finish(0);
    }
    if (now - start_ms >= timeout_ms) {
        emu_log("osumrun: timeout (%llu damage calls)\n", (unsigned long long)win.damage_count);
        finish(3);
    }
}

static void attach_buffer(int fd) {
    struct stat st;
    if (fstat(fd, &st) != 0) return;
    int keep = dup(fd);
    size_t bytes = (size_t)win.w * win.h * BYTES_PER_PIXEL;
    if ((size_t)st.st_size < bytes) bytes = st.st_size;
    void *p = mmap(NULL, bytes, PROT_READ, MAP_SHARED, keep, 0);
    if (p == MAP_FAILED) return;
    win.fd = keep;
    win.buf = p;
    win.buf_bytes = bytes;
}

// WIG_BLIT: copy a w x h rectangle at (x, y) from guest memory (stride in pixels) into the window picture.
static long blit(long handle, long xy, long wh, const uint8_t *src, long stride_px) {
    if (!win.open || handle != WIN_HANDLE) return -EINVAL;
    long x = (xy >> 16) & 0xFFFF, y = xy & 0xFFFF, w = (wh >> 16) & 0xFFFF, h = wh & 0xFFFF;
    if (!win.own) win.own = calloc((size_t)win.w * win.h, BYTES_PER_PIXEL);
    win.buf = win.own;
    for (long r = 0; r < h && y + r < win.h; r++) {
        long cols = x + w > win.w ? win.w - x : w;
        if (cols > 0) memcpy(win.own + ((y + r) * win.w + x) * BYTES_PER_PIXEL, src + r * stride_px * BYTES_PER_PIXEL, cols * BYTES_PER_PIXEL);
    }
    note_damage();
    if (emu_trace) emu_log("osumrun: blit x=%ld y=%ld w=%ld h=%ld\n", x, y, w, h);
    return 0;
}

static long screen_call(long which, long a1, long a2) {
    switch (which) {
    case WS_W: return emu_screen_w;
    case WS_H: return emu_screen_h;
    case WS_CLIPLEN: return 0;
    case WS_SCALE: return emu_scale_pct >= 200 ? 2 : 1;
    case WS_HEADS: return 1;
    case WS_STARTHEAD: return 0;
    case WS_DISPMODE: return 0;
    case WS_SCALEPCT: return emu_scale_pct;
    case WS_RECPCT: return emu_scale_pct;
    case WS_HEAD:
        if (a2 == 4) return a1 == 0;
        if (a1 != 0) return -EINVAL;
        if (a2 == 0 || a2 == 1) return 0;
        if (a2 == 2) return emu_screen_w;
        if (a2 == 3) return emu_screen_h;
        if (a2 == 5) return emu_scale_pct;
        return -EINVAL;
    }
    return -EINVAL;
}

static long info_call(long field) {
    switch (field) {
    case WI_W: return win.w;
    case WI_H: return win.h;
    case WI_X: return win.x;
    case WI_Y: return win.y;
    case WI_ID: return WIN_ID;
    case WI_EVENTS: return 0;
    case WI_FOCUS: return 1;
    case WI_LAYER: return 1;
    case WI_WORKX: case WI_WORKY: return 0;
    case WI_WORKW: return emu_screen_w;
    case WI_WORKH: return emu_screen_h - TASKBAR_HEIGHT * emu_scale_pct / 100;
    case WI_SHARED: return 1;
    case WI_SCALEPCT: return emu_scale_pct;
    }
    return 0;
}

int wm_syscall(long nr, long a0, long a1, long a2, long a3, long a4, long *ret) {
    switch (nr) {
    case WIG_BLIT: *ret = blit(a0, a1, a2, (const uint8_t *)a3, a4); return 1;
    case WIG_SCREEN: *ret = screen_call(a0, a1, a2); return 1;
    case WIG_CLIPSET: case WIG_CLIPGET: *ret = 0; return 1;
    case WM_CREATE:
        win.open = 1;
        win.x = (a0 >> 16) & 0xFFFF;
        win.y = a0 & 0xFFFF;
        win.w = (a1 >> 16) & 0xFFFF;
        win.h = a1 & 0xFFFF;
        if (a4 != 0) attach_buffer((int)(a4 - 1));
        *ret = WIN_HANDLE;
        return 1;
    case WM_SETBUF: attach_buffer((int)a1); *ret = 0; return 1;
    case WM_DAMAGE:
        note_damage();
        if (emu_trace) emu_log("osumrun: damage x=%ld y=%ld w=%ld h=%ld\n", (a1 >> 16) & 0xFFFF, a1 & 0xFFFF, (a2 >> 16) & 0xFFFF, a2 & 0xFFFF);
        *ret = 0;
        return 1;
    case WM_EVENT:
        // OSUMRUN_FIRST_FRAME: a poll after drawing means one picture is complete; keep it before a later one can repair it
        if (getenv("OSUMRUN_FIRST_FRAME") && win.damage_count > 0 && has_picture()) finish(0);
        *ret = pointer_event((uint64_t *)a1);
        if (*ret == 0) check_idle();
        return 1;
    case WM_INFO: *ret = info_call(a1); return 1;
    case WM_SIZE:
        // The guest paints the whole picture again after a resize.
        free(win.own);
        win.own = NULL;
        win.buf = NULL;
        win.w = (a1 >> 16) & 0xFFFF;
        win.h = a1 & 0xFFFF;
        *ret = 0;
        return 1;
    case WM_LIST: *ret = 0; return 1;
    case WM_FLUSH: case WM_STATE: case WM_TITLE: case WM_APP: case WM_CLOSE:
        *ret = 0;
        return 1;
    }
    return 0;
}
