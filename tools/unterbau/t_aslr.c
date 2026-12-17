/* SPDX-License-Identifier: GPL-2.0-only
 * t_aslr: the same PIE program started several times must see different code, stack, brk and mmap addresses
 * (kernel/ldr/aslr.fi). With the boot word `noaslr` every start sees the same layout (words.txt counter-proof).
 */
#define TNAME "aslr"
#include "t.h"
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/wait.h>

#define RUNS 8
#define COLS 5
#define LAZY_BYTES (32UL << 20)
static const char *col_name[COLS] = { "pie_varies", "stack_varies", "brk_varies", "mmap_small_varies", "mmap_lazy_varies" };

static int child_report(void)
{
    int local = 0;
    void *small = mmap(0, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    void *lazy = mmap(0, LAZY_BYTES, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (small == MAP_FAILED || lazy == MAP_FAILED)
        return 3;
    printf("ASLR %lx %lx %lx %lx %lx\n", (unsigned long)(void *)child_report, (unsigned long)&local,
           (unsigned long)sbrk(0), (unsigned long)small, (unsigned long)lazy);
    fflush(stdout);
    return 0;
}

static int run_once(unsigned long v[COLS])
{
    int fds[2];
    if (pipe(fds))
        return -1;
    pid_t pid = fork();
    if (pid == 0) {
        dup2(fds[1], 1);
        close(fds[0]);
        char *av[] = { "t_aslr", "child", 0 };
        execv("/bin/t_aslr", av);
        _exit(127);
    }
    close(fds[1]);
    char buf[256] = { 0 };
    ssize_t n = read(fds[0], buf, sizeof buf - 1);
    close(fds[0]);
    int st = 0;
    waitpid(pid, &st, 0);
    if (n <= 0 || !WIFEXITED(st) || WEXITSTATUS(st) != 0)
        return -1;
    return sscanf(buf, "ASLR %lx %lx %lx %lx %lx", &v[0], &v[1], &v[2], &v[3], &v[4]) == COLS ? 0 : -1;
}

static int distinct(unsigned long all[RUNS][COLS], int col)
{
    int seen = 0;
    for (int i = 0; i < RUNS; i++) {
        int dup = 0;
        for (int j = 0; j < i; j++)
            if (all[j][col] == all[i][col])
                dup = 1;
        seen += !dup;
    }
    return seen;
}

int main(int argc, char **argv)
{
    if (argc > 1 && !strcmp(argv[1], "child"))
        return child_report();
    static unsigned long all[RUNS][COLS];
    int ok = 0;
    for (int i = 0; i < RUNS; i++)
        if (run_once(all[i]) == 0)
            ok++;
    CHECK("children_run", ok == RUNS, "ok=%d of %d", ok, RUNS);
    if (ok != RUNS)
        return 1;
    for (int c = 0; c < COLS; c++) {
        int d = distinct(all, c);
        t_emit(col_name[c], d >= 2 ? "PASS" : "FAIL", "distinct=%d first=%lx second=%lx", d, all[0][c], all[1][c]);
    }
    return 0;
}
