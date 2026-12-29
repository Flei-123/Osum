// SPDX-License-Identifier: GPL-2.0-only
// fsx for shared mappings: four processes hit every page of one file with write, read, store, load, msync and remap.
// Each owns every fourth 64-byte stripe, so each page is contended while every byte has exactly one expected value.
//   t_mapfsx [dir]          run and check, leaving the file behind
//   t_mapfsx [dir] verify   check the file against the model rebuilt from the same seeds
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>

#define PAGE 4096L
#define PAGES 16L
#define SIZE (PAGES * PAGE)
#define STRIPE 64L
#define WORKERS 4
#define OPS 50000

static unsigned char *model;

static void check(const char *name, int ok) {
    printf("T mapfsx.%s %s\n", name, ok ? "PASS" : "FAIL");
    fflush(stdout);
}

static unsigned next(unsigned *s) {
    *s = *s * 1103515245u + 12345u;
    return *s >> 8;
}

struct view {
    char *p;
    long first, pages;
};

static int remap(int f, struct view *v, unsigned *seed) {
    if (v->p) munmap(v->p, v->pages * PAGE);
    v->first = next(seed) % PAGES;
    v->pages = 1 + next(seed) % (PAGES - v->first);
    v->p = mmap(0, v->pages * PAGE, PROT_READ | PROT_WRITE, MAP_SHARED, f, v->first * PAGE);
    return v->p != MAP_FAILED;
}

// A random range inside one stripe of worker `w`.
static long pick(unsigned *seed, int w, long *len) {
    long stripe = w + WORKERS * (long)(next(seed) % (SIZE / STRIPE / WORKERS));
    long skip = next(seed) % STRIPE;
    *len = 1 + next(seed) % (STRIPE - skip);
    return stripe * STRIPE + skip;
}

// Says which bytes differ; that is what tells a lost update from a stale page.
static int same(const char *how, const void *got, long off, long len) {
    const unsigned char *g = got;
    for (long i = 0; i < len; i++) {
        if (g[i] != model[off + i]) {
            printf("T debug %s off=%ld got=%02x want=%02x\n", how, off + i, g[i], model[off + i]);
            return 0;
        }
    }
    return 1;
}

static int one_op(int f, struct view *v, unsigned *seed, int w) {
    long len, off = pick(seed, w, &len);
    unsigned kind = next(seed) % 100;
    unsigned char data[STRIPE];
    int mapped = off >= v->first * PAGE && off + len <= (v->first + v->pages) * PAGE;
    char *at = v->p + (off - v->first * PAGE);
    memset(data, (int)(next(seed) & 0xFF), sizeof data);
    if (kind < 25) {
        memcpy(model + off, data, len);
        return pwrite(f, data, len, off) == len;
    }
    if (kind < 50) return pread(f, data, len, off) == len && same("pread", data, off, len);
    if (kind < 72 && mapped) {
        memcpy(at, data, len);
        memcpy(model + off, data, len);
        return 1;
    }
    if (kind < 96 && mapped) return same("load", at, off, len);
    if (kind == 96) return msync(v->p, v->pages * PAGE, MS_SYNC) == 0;
    if (kind == 97) return next(seed) % 16 ? 1 : fsync(f) == 0;
    return remap(f, v, seed);
}

static int work(const char *path, int w) {
    unsigned seed = 1000u + w;
    int f = open(path, O_RDWR);
    struct view v = {0, 0, 0};
    if (f < 0 || !remap(f, &v, &seed)) return 1;
    for (int i = 0; i < OPS; i++) {
        if (!one_op(f, &v, &seed, w)) {
            printf("T debug mapfsx worker=%d op=%d\n", w, i);
            return 1;
        }
    }
    return 0;
}

static void create(const char *path) {
    int f = open(path, O_CREAT | O_TRUNC | O_RDWR, 0644);
    if (f < 0 || ftruncate(f, SIZE)) check("setup", 0);
    close(f);
}

static int file_is_model(const char *path) {
    static unsigned char got[SIZE];
    int f = open(path, O_RDONLY);
    int ok = pread(f, got, SIZE, 0) == SIZE && !memcmp(got, model, SIZE);
    close(f);
    return ok;
}

// The final model is reproducible from the seeds: replaying without files gives the bytes a reboot must find.
static void save_model(const char *dir) {
    char path[256];
    snprintf(path, sizeof path, "%s/fsx.model", dir);
    int f = open(path, O_CREAT | O_TRUNC | O_WRONLY, 0644);
    check("model_saved", write(f, model, SIZE) == SIZE && fsync(f) == 0);
    close(f);
}

static void verify(const char *dir, const char *path) {
    char saved[256];
    snprintf(saved, sizeof saved, "%s/fsx.model", dir);
    int f = open(saved, O_RDONLY);
    check("reboot_same_bytes", read(f, model, SIZE) == SIZE && file_is_model(path));
    close(f);
}

int main(int argc, char **argv) {
    const char *dir = argc > 1 ? argv[1] : "/w";
    char path[256];
    snprintf(path, sizeof path, "%s/fsx", dir);
    model = mmap(0, SIZE, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    if (argc > 2) {
        verify(dir, path);
        return 0;
    }
    create(path);
    for (int w = 0; w < WORKERS; w++)
        if (fork() == 0) _exit(work(path, w));
    int good = 1, st = 0;
    while (wait(&st) > 0) good &= WIFEXITED(st) && WEXITSTATUS(st) == 0;
    check("ops_match_model", good);
    check("file_matches_model", file_is_model(path));
    int f = open(path, O_RDWR);
    check("fsync_returns", fsync(f) == 0);
    close(f);
    save_model(dir);
    return 0;
}
