// SPDX-License-Identifier: GPL-2.0-only
// Fake OrientOS kernel: routes the guest's system calls to the window server (wm.c), the bus (bus.c) or the host.
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>

#include "emu.h"

#define NR_MEMFD_CREATE 319
#define MFD_FRAMES_FLAG 0x40000000UL // OrientOS-only flag: frames shared with the window server
#define WIG_FIRST 1800
#define WIG_LAST 1899
#define WM_FIRST 2100
#define WM_LAST 2199
#define CUSTOM_FIRST 1000

int emu_trace;
int emu_screen_w = 1280, emu_screen_h = 800, emu_scale_pct = 100;

void emu_log(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    char buf[512];
    int n = vsnprintf(buf, sizeof buf, fmt, ap);
    va_end(ap);
    if (n > 0) syscall(SYS_write, 2, buf, n < (int)sizeof buf ? n : (int)sizeof buf - 1);
}

static int env_int(const char *name, int fallback) {
    const char *v = getenv(name);
    return v && *v ? atoi(v) : fallback;
}

void emu_init(void) {
    emu_trace = env_int("OSUMRUN_TRACE", 0);
    emu_screen_w = env_int("OSUMRUN_W", emu_screen_w);
    emu_screen_h = env_int("OSUMRUN_H", emu_screen_h);
    emu_scale_pct = env_int("OSUMRUN_SCALE_PCT", emu_scale_pct);
    wm_init();
}

// OSUMRUN_TRACE=2: which files the guest looks for (this is how the fixture tree is derived).
static void trace_path(long nr, long a0, long a1, long result) {
    if (nr == SYS_open || nr == SYS_stat || nr == SYS_access || nr == SYS_lstat || nr == SYS_unlink || nr == SYS_mkdir)
        emu_log("osumrun: path nr=%ld %s -> %ld\n", nr, (const char *)a0, result);
    else if (nr == SYS_openat)
        emu_log("osumrun: path nr=%ld %s -> %ld\n", nr, (const char *)a1, result);
}

// ---- directory listings --------------------------------------------------------------------------------------------
// The image file system lists a directory in creation order; the host file system uses hash order. The fixture tree is
// built in the image's order (alphabetical per mkfs argument), so entries are served sorted by name to match it.
#define MAX_DIR_FDS 64
#define DIR_CHUNK 32768

struct linux_dirent64 {
    uint64_t d_ino;
    int64_t d_off;
    unsigned short d_reclen;
    unsigned char d_type;
    char d_name[];
};

struct dirlist {
    int fd;
    char *data;
    size_t len, pos;
};
static struct dirlist dirs[MAX_DIR_FDS];

static int compare_names(const void *a, const void *b) {
    return strcmp((*(struct linux_dirent64 *const *)a)->d_name, (*(struct linux_dirent64 *const *)b)->d_name);
}

static struct dirlist *dirlist_for(int fd) {
    for (int i = 0; i < MAX_DIR_FDS; i++)
        if (dirs[i].data && dirs[i].fd == fd) return &dirs[i];
    return NULL;
}

static void dirlist_drop(int fd) {
    struct dirlist *d = dirlist_for(fd);
    if (d) {
        free(d->data);
        d->data = NULL;
    }
}

static struct dirlist *dirlist_load(int fd) {
    struct dirlist *slot = NULL;
    for (int i = 0; i < MAX_DIR_FDS && !slot; i++)
        if (!dirs[i].data) slot = &dirs[i];
    if (!slot) return NULL;
    size_t cap = DIR_CHUNK, len = 0;
    char *raw = malloc(cap);
    long n;
    while ((n = syscall(SYS_getdents64, fd, raw + len, cap - len)) > 0) {
        len += n;
        if (cap - len < DIR_CHUNK) raw = realloc(raw, cap *= 2);
    }
    size_t count = 0;
    for (size_t at = 0; at < len; at += ((struct linux_dirent64 *)(raw + at))->d_reclen) count++;
    struct linux_dirent64 **order = malloc(sizeof *order * (count + 1));
    size_t k = 0;
    for (size_t at = 0; at < len; at += ((struct linux_dirent64 *)(raw + at))->d_reclen) order[k++] = (struct linux_dirent64 *)(raw + at);
    qsort(order, count, sizeof *order, compare_names);
    char *sorted = malloc(len + 1);
    size_t out = 0;
    for (size_t i = 0; i < count; i++) {
        memcpy(sorted + out, order[i], order[i]->d_reclen);
        ((struct linux_dirent64 *)(sorted + out))->d_off = out + order[i]->d_reclen;
        out += order[i]->d_reclen;
    }
    free(order);
    free(raw);
    slot->fd = fd;
    slot->data = sorted;
    slot->len = out;
    slot->pos = 0;
    return slot;
}

static long sorted_getdents(int fd, char *buf, size_t count) {
    struct dirlist *d = dirlist_for(fd);
    if (!d) d = dirlist_load(fd);
    if (!d) return -ENOMEM;
    size_t used = 0;
    while (d->pos < d->len) {
        unsigned short reclen = ((struct linux_dirent64 *)(d->data + d->pos))->d_reclen;
        if (used + reclen > count) break;
        memcpy(buf + used, d->data + d->pos, reclen);
        used += reclen;
        d->pos += reclen;
    }
    return used;
}

long emu_syscall(long nr, long a0, long a1, long a2, long a3, long a4, long a5) {
    long ret = 0;
    if (nr == SYS_getdents64) return sorted_getdents((int)a0, (char *)a1, (size_t)a2);
    if (nr == SYS_close) dirlist_drop((int)a0);
    if (nr == SYS_lseek && a1 == 0 && dirlist_for((int)a0)) {
        dirlist_for((int)a0)->pos = 0;
        return 0;
    }
    if (nr == NR_MEMFD_CREATE) {
        long r = syscall(nr, a0, a1 & ~MFD_FRAMES_FLAG);
        return r < 0 ? -errno : r;
    }
    if (nr >= WIG_FIRST && nr <= WM_LAST) {
        if (wm_syscall(nr, a0, a1, a2, a3, a4, &ret)) return ret;
        // Device queries (display, audio) share this number range with the window server.
        if (bus_syscall(nr, a0, a1, a2, a3, a4, &ret)) return ret;
    } else if (nr >= CUSTOM_FIRST) {
        if (bus_syscall(nr, a0, a1, a2, a3, a4, &ret)) return ret;
    } else {
        if (bus_syscall(nr, a0, a1, a2, a3, a4, &ret)) return ret; // Linux-numbered calls with their own meaning here
        long r = syscall(nr, a0, a1, a2, a3, a4, a5);
        long result = r < 0 ? -errno : r;
        if (emu_trace >= 2) trace_path(nr, a0, a1, result);
        return result;
    }
    static uint8_t seen[4096];
    if (nr >= 0 && nr < 4096 && !seen[nr]) {
        seen[nr] = 1;
        emu_log("osumrun: unhandled syscall %ld (%#lx %#lx %#lx %#lx %#lx)\n", nr, a0, a1, a2, a3, a4);
    }
    return -ENOSYS;
}
