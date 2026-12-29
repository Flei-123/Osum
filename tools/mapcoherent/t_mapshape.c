// SPDX-License-Identifier: GPL-2.0-only
// Shapes of shared file mappings that must behave as on Linux: offsets that overlap, big and read-only mappings,
// mremap, truncate, and the end of a process. Runs on Linux (reference) and in the guest.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>

#define PAGE 4096L
#define BIG_PAGES 4096L

static const char *dir = "/w";

static void check(const char *name, int ok) {
    printf("T mapshape.%s %s\n", name, ok ? "PASS" : "FAIL");
    fflush(stdout);
}

static int make(const char *name, long pages) {
    char path[256], page[PAGE];
    snprintf(path, sizeof path, "%s/%s", dir, name);
    int f = open(path, O_CREAT | O_TRUNC | O_RDWR, 0644);
    memset(page, '.', sizeof page);
    for (long i = 0; i < pages; i++)
        if (write(f, page, PAGE) != PAGE) check("setup", 0);
    return f;
}

static char *map_at(int f, long pages, long first, int prot) {
    char *p = mmap(0, pages * PAGE, prot, MAP_SHARED, f, first * PAGE);
    return p == MAP_FAILED ? NULL : p;
}

static char byte_at(int f, long off) {
    char c = '?';
    return pread(f, &c, 1, off) == 1 ? c : '?';
}

static void overlapping_offsets(void) {
    int f = make("overlap", 8);
    char *low = map_at(f, 4, 0, PROT_READ | PROT_WRITE);
    char *high = map_at(f, 6, 2, PROT_READ | PROT_WRITE);
    if (!low || !high) { check("overlap_maps", 0); return; }
    low[3 * PAGE] = 'L';
    check("overlap_low_to_high", high[PAGE] == 'L');
    high[0] = 'H';
    check("overlap_high_to_low", low[2 * PAGE] == 'H');
    munmap(high, 6 * PAGE);
    munmap(low, 4 * PAGE);
    check("overlap_on_file", byte_at(f, 3 * PAGE) == 'L' && byte_at(f, 2 * PAGE) == 'H');
    close(f);
}

static void big_mapping(void) {
    int f = make("big", BIG_PAGES);
    char *p = map_at(f, BIG_PAGES, 0, PROT_READ | PROT_WRITE);
    if (!p) { check("big_maps", 0); return; }
    p[(BIG_PAGES - 1) * PAGE] = 'B';
    munmap(p, BIG_PAGES * PAGE);
    check("big_maps", byte_at(f, (BIG_PAGES - 1) * PAGE) == 'B');
    close(f);
}

static void readonly_first(void) {
    int f = make("ro", 2);
    char *r = map_at(f, 2, 0, PROT_READ);
    if (!r) { check("ro_maps", 0); return; }
    (void)!pwrite(f, "w", 1, 1);
    check("ro_sees_write", r[1] == 'w');
    char *w = map_at(f, 2, 0, PROT_READ | PROT_WRITE);
    if (!w) { check("ro_maps", 0); return; }
    w[PAGE] = 's';
    check("ro_sees_store", r[PAGE] == 's');
    munmap(w, 2 * PAGE);
    munmap(r, 2 * PAGE);
    close(f);
}

static void remapped(void) {
    int f = make("remap", 8);
    char *p = map_at(f, 2, 0, PROT_READ | PROT_WRITE);
    if (!p) { check("mremap_returns", 0); return; }
    p[5] = 'a';
    char *q = mremap(p, 2 * PAGE, 8 * PAGE, MREMAP_MAYMOVE);
    if (q == MAP_FAILED) { check("mremap_returns", 0); return; }
    check("mremap_returns", q[5] == 'a');
    q[PAGE] = 'b';
    q[6 * PAGE] = 'c';
    check("mremap_store_seen_by_read", byte_at(f, PAGE) == 'b' && byte_at(f, 6 * PAGE) == 'c');
    (void)!pwrite(f, "d", 1, 7 * PAGE);
    check("mremap_sees_write", q[7 * PAGE] == 'd');
    munmap(q, 8 * PAGE);
    check("mremap_on_file", byte_at(f, 5) == 'a' && byte_at(f, PAGE) == 'b' && byte_at(f, 6 * PAGE) == 'c');
    close(f);
}

// 1 = the access killed the child with SIGBUS.
static int bus_at(volatile char *p) {
    pid_t kid = fork();
    if (kid == 0) {
        char c = *p;
        _exit(c == 1);
    }
    int st = 0;
    waitpid(kid, &st, 0);
    return WIFSIGNALED(st) && WTERMSIG(st) == SIGBUS;
}

static void shrink_and_grow(void) {
    int f = make("shrink", 4);
    char *p = map_at(f, 4, 0, PROT_READ | PROT_WRITE);
    if (!p) { check("shrink_maps", 0); return; }
    p[2 * PAGE] = 'x';
    (void)!ftruncate(f, PAGE + 100);
    check("sigbus_after_shrink", bus_at(p + 2 * PAGE));
    check("tail_page_readable", p[PAGE + 200] == 0 && p[PAGE] == '.');
    (void)!ftruncate(f, 4 * PAGE);
    check("grown_reads_zero", p[2 * PAGE] == 0 && p[3 * PAGE] == 0);
    p[3 * PAGE] = 'g';
    munmap(p, 4 * PAGE);
    check("grown_store_on_file", byte_at(f, 3 * PAGE) == 'g');
    close(f);
}

static void beyond_end(void) {
    int f = make("beyond", 1);
    char *p = map_at(f, 4, 0, PROT_READ | PROT_WRITE);
    if (!p) { check("beyond_maps", 0); return; }
    check("sigbus_past_end", bus_at(p + 2 * PAGE));
    (void)!pwrite(f, "e", 1, 2 * PAGE);
    check("write_extends_into_map", p[2 * PAGE] == 'e' && p[PAGE] == 0);
    p[PAGE] = 'f';
    munmap(p, 4 * PAGE);
    check("extended_store_on_file", byte_at(f, PAGE) == 'f');
    close(f);
}

static void exit_without_unmap(void) {
    int f = make("exit", 2);
    pid_t kid = fork();
    if (kid == 0) {
        char *p = map_at(f, 2, 0, PROT_READ | PROT_WRITE);
        if (p) p[PAGE + 1] = 'q';
        _exit(0);
    }
    waitpid(kid, 0, 0);
    check("exit_keeps_store", byte_at(f, PAGE + 1) == 'q');
    close(f);
}

static void partial_unmap(void) {
    int f = make("partial", 4);
    char *p = map_at(f, 4, 0, PROT_READ | PROT_WRITE);
    if (!p) { check("partial_unmap_keeps_rest", 0); return; }
    p[1] = 'h';
    munmap(p, PAGE);
    p[2 * PAGE] = 'm';
    munmap(p + 2 * PAGE, PAGE);
    p[PAGE] = 'n';
    p[3 * PAGE] = 't';
    munmap(p + PAGE, PAGE);
    munmap(p + 3 * PAGE, PAGE);
    check("partial_unmap_keeps_rest",
          byte_at(f, 1) == 'h' && byte_at(f, PAGE) == 'n' && byte_at(f, 2 * PAGE) == 'm' && byte_at(f, 3 * PAGE) == 't');
    close(f);
}

static void exec_without_unmap(void) {
    int f = make("exec", 2);
    pid_t kid = fork();
    if (kid == 0) {
        char *p = map_at(f, 2, 0, PROT_READ | PROT_WRITE);
        if (p) p[PAGE + 2] = 'x';
        execl("/bin/t_mapnop", "t_mapnop", (char *)0);
        execl("/bin/true", "true", (char *)0);
        _exit(1);
    }
    int st = 0;
    waitpid(kid, &st, 0);
    check("exec_keeps_store", st == 0 && byte_at(f, PAGE + 2) == 'x');
    close(f);
}

static void readonly_descriptor(void) {
    make("perm", 1);
    char path[256];
    snprintf(path, sizeof path, "%s/perm", dir);
    int f = open(path, O_RDONLY);
    char *p = map_at(f, 1, 0, PROT_READ);
    check("readonly_stays_readonly", p && mprotect(p, PAGE, PROT_READ | PROT_WRITE) != 0 && errno == EACCES);
    close(f);
}

int main(int argc, char **argv) {
    if (strstr(argv[0], "t_mapnop")) return 0;
    if (argc > 1) dir = argv[1];
    overlapping_offsets();
    big_mapping();
    readonly_first();
    remapped();
    shrink_and_grow();
    beyond_end();
    exit_without_unmap();
    readonly_descriptor();
    partial_unmap();
    exec_without_unmap();
    printf("T mapshape.done PASS\n");
    return 0;
}
