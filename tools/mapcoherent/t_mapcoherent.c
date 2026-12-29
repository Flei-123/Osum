// SPDX-License-Identifier: GPL-2.0-only
// A file and its MAP_SHARED mapping are one thing, across two processes and a reboot.
//   t_mapcoherent          writes, checks live, then holds one mapping open (the gate kills the machine there)
//   t_mapcoherent verify   checks what reached the disk
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

#define DIRW "/w"
#define PAGE 4096
#define LEN (4 * PAGE)

static void check(const char *name, int ok) {
    printf("T mapcoherent.%s %s\n", name, ok ? "PASS" : "FAIL");
    fflush(stdout);
}

static int make_file(const char *path, char fill) {
    char page[PAGE];
    memset(page, fill, sizeof page);
    int f = open(path, O_CREAT | O_TRUNC | O_RDWR, 0644);
    for (int i = 0; i < LEN / PAGE; i++)
        if (write(f, page, PAGE) != PAGE) check("setup", 0);
    return f;
}

static char *map(int f) {
    return mmap(0, LEN, PROT_READ | PROT_WRITE, MAP_SHARED, f, 0);
}

static char byte_at(int f, long off) {
    char c = '?';
    return pread(f, &c, 1, off) == 1 ? c : '?';
}

static char file_byte(const char *path, long off) {
    int f = open(path, O_RDONLY);
    char c = byte_at(f, off);
    close(f);
    return c;
}

// The child stores through the mapping, the parent writes into the same page with write().
static void two_processes(void) {
    int f = make_file(DIRW "/two", '.');
    char *p = map(f);
    int go[2], done[2];
    char c = 0;
    if (pipe(go) || pipe(done)) check("setup", 0);
    pid_t kid = fork();
    if (kid == 0) {
        p[0] = 'M';
        (void)!write(done[1], "x", 1);
        (void)!read(go[0], &c, 1);
        check("write_visible_to_map", p[1] == 'W');
        p[2] = 'N';
        _exit(0);
    }
    (void)!read(done[0], &c, 1);
    printf("T debug read=%c map=%c\n", byte_at(f, 0), p[0]);
    check("store_visible_to_read", byte_at(f, 0) == 'M');
    (void)!pwrite(f, "W", 1, 1);
    (void)!write(go[1], "x", 1);
    waitpid(kid, 0, 0);
    munmap(p, LEN);
    printf("T debug after=%c%c%c\n", byte_at(f, 0), byte_at(f, 1), byte_at(f, 2));
    check("no_lost_write", byte_at(f, 0) == 'M' && byte_at(f, 1) == 'W' && byte_at(f, 2) == 'N');
    close(f);
}

static void truncated_tail(void) {
    int f = make_file(DIRW "/cut", 'o');
    char *p = map(f);
    p[PAGE + 7] = 'S';
    (void)!ftruncate(f, PAGE);
    (void)!ftruncate(f, LEN);
    munmap(p, LEN);
    check("truncate_stays_cut", byte_at(f, PAGE + 7) == 0);
    close(f);
}

// The inode number of the removed file is free for the next one; the old mapping must not write into it.
static void reused_inode(void) {
    int f = make_file(DIRW "/gone", 'g');
    char *p = map(f);
    close(f);
    unlink(DIRW "/gone");
    close(make_file(DIRW "/next", 'n'));
    p[0] = 'X';
    p[PAGE] = 'X';
    munmap(p, LEN);
    check("unlinked_map_writes_nowhere", file_byte(DIRW "/next", 0) == 'n' && file_byte(DIRW "/next", PAGE) == 'n');
}

// fsync alone has to carry the stores to the disk: the mapping is never unmapped.
static void hold_synced(void) {
    int f = make_file(DIRW "/sync", '.');
    char *p = map(f);
    p[PAGE + 3] = 'F';
    check("fsync_returns", fsync(f) == 0);
    printf("T mapcoherent.hold ready\n");
    fflush(stdout);
    for (;;) pause();
}

int main(int argc, char **argv) {
    mkdir(DIRW, 0755);
    if (argc > 1 && !strcmp(argv[1], "verify")) {
        check("reboot_two_processes", file_byte(DIRW "/two", 0) == 'M' && file_byte(DIRW "/two", 1) == 'W' && file_byte(DIRW "/two", 2) == 'N');
        check("reboot_truncate", file_byte(DIRW "/cut", PAGE + 7) == 0);
        check("reboot_next_file", file_byte(DIRW "/next", 0) == 'n' && file_byte(DIRW "/next", PAGE) == 'n');
        check("reboot_fsynced_store", file_byte(DIRW "/sync", PAGE + 3) == 'F');
        printf("T mapcoherent.verified done\n");
        return 0;
    }
    two_processes();
    truncated_tail();
    reused_inode();
    hold_synced();
    return 0;
}
