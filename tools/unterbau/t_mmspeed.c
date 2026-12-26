/* SPDX-License-Identifier: GPL-2.0-only
 * The kernel handles large mappings as runs of page table entries: check that the
 * runs keep the meaning of every page, and that the per-page slow path does not
 * come back. Speed limits are multiples of a calibration loop measured in the same
 * boot, so host load does not decide the result; the best of several rounds counts.
 */
#define TNAME "mmspeed"
#include "t.h"
#include <pthread.h>
#include <setjmp.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <time.h>

#define BYTES (64UL << 20)
#define PAGE 4096UL
#define PAGES (BYTES / PAGE)
#define ROUNDS 8
#define SPINNERS 3

/* Allowed cost in calibration loops (one volatile increment per page each). With a
 * call chain per page: mprotect ~14, munmap ~46, fork ~60, spinners ~1000. */
#define MAX_MPROTECT 4
#define MAX_MUNMAP 25
#define MAX_FORK 30
#define MAX_FORK_SPINNERS 300

static sigjmp_buf fault_return;
static volatile int stop;

static void on_fault(int sig, siginfo_t *si, void *uc) { (void)sig; (void)si; (void)uc; siglongjmp(fault_return, 1); }

static int faults_on_write(volatile char *p)
{
    if (sigsetjmp(fault_return, 1))
        return 1;
    *p = 9;
    return 0;
}

static int faults_on_read(volatile char *p)
{
    if (sigsetjmp(fault_return, 1))
        return 1;
    (void)*p;
    return 0;
}

static long long now_ns(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (long long)t.tv_sec * 1000000000LL + t.tv_nsec;
}

static long long calibrate(void)
{
    long long best = 1LL << 62;
    for (int r = 0; r < ROUNDS; r++) {
        volatile unsigned long n = 0;
        long long t0 = now_ns();
        for (unsigned long i = 0; i < PAGES; i++)
            n++;
        long long t = now_ns() - t0;
        if (t < best)
            best = t;
    }
    return best ? best : 1;
}

static char *map_touched(void)
{
    char *m = mmap(0, BYTES, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (m == MAP_FAILED) {
        FAIL("map", "errno=%d", errno);
        _exit(1);
    }
    for (unsigned long i = 0; i < PAGES; i++)
        m[i * PAGE] = (char)(i % 127);
    return m;
}

static long first_wrong(const char *m, unsigned long from, unsigned long to)
{
    for (unsigned long i = from; i < to; i++)
        if (m[i * PAGE] != (char)(i % 127))
            return (long)i;
    return -1;
}

static void check_protect(char *m)
{
    /* odd offsets so that the run has a head and a tail shorter than the unrolled step */
    CHECK("protect_ro", !mprotect(m + PAGE, 1027 * PAGE, PROT_READ), "errno=%d", errno);
    CHECK("ro_faults", faults_on_write(m + PAGE) && faults_on_write(m + 514 * PAGE) && faults_on_write(m + 1027 * PAGE), "a write went through");
    CHECK("neighbours_writable", !faults_on_write(m + 1) && !faults_on_write(m + 1028 * PAGE + 1), "outside the range became read-only");
    CHECK("protect_rw", !mprotect(m + PAGE, 1027 * PAGE, PROT_READ | PROT_WRITE), "errno=%d", errno);
    CHECK("rw_writes", !faults_on_write(m + 514 * PAGE + 1), "still read-only");
    CHECK("protect_data", first_wrong(m, 0, PAGES) < 0, "page %ld", first_wrong(m, 0, PAGES));
    CHECK("protect_none", !mprotect(m + 8 * PAGE, 9 * PAGE, PROT_NONE) && faults_on_read(m + 12 * PAGE), "PROT_NONE readable");
    CHECK("protect_back", !mprotect(m + 8 * PAGE, 9 * PAGE, PROT_READ | PROT_WRITE) && first_wrong(m, 8, 17) < 0, "errno=%d", errno);
}

static void check_hole(void)
{
    char *m = mmap(0, 8 * PAGE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    memset(m, 1, 8 * PAGE);
    munmap(m + 4 * PAGE, PAGE);
    errno = 0;
    CHECK("hole_enomem", mprotect(m, 8 * PAGE, PROT_READ) == -1 && errno == ENOMEM, "errno=%d", errno);
    CHECK("hole_unmapped", faults_on_read(m + 4 * PAGE), "the unmapped page is readable");
    munmap(m, 8 * PAGE);
}

static void check_fork(char *m)
{
    int status = 0;
    pid_t pid = fork();
    if (pid == 0) {
        if (first_wrong(m, 0, PAGES) >= 0)
            _exit(2);
        for (unsigned long i = 0; i < PAGES; i += 3)
            m[i * PAGE] = 100;
        _exit(m[0] == 100 ? 0 : 3);
    }
    waitpid(pid, &status, 0);
    CHECK("fork_child", WIFEXITED(status) && WEXITSTATUS(status) == 0, "status=0x%x", status);
    CHECK("fork_parent_data", first_wrong(m, 0, PAGES) < 0, "page %ld", first_wrong(m, 0, PAGES));
    for (unsigned long i = 0; i < PAGES; i++)
        m[i * PAGE] = (char)(i % 127);
    CHECK("fork_parent_writes", first_wrong(m, 0, PAGES) < 0, "page %ld", first_wrong(m, 0, PAGES));
}

/* A child keeps the pages shared while the parent unmaps its half: the child's view must survive. */
static void check_munmap_shared(void)
{
    char *m = map_touched();
    int go[2], status = 0;
    char c = 0;
    if (pipe(go))
        return;
    pid_t pid = fork();
    if (pid == 0) {
        (void)!read(go[0], &c, 1);
        _exit(first_wrong(m, 0, PAGES) < 0 ? 0 : 2);
    }
    CHECK("unmap_cow", !munmap(m, BYTES) && faults_on_read(m + 700 * PAGE), "errno=%d", errno);
    char *other = map_touched();
    (void)!write(go[1], "x", 1);
    waitpid(pid, &status, 0);
    CHECK("unmap_cow_child", WIFEXITED(status) && WEXITSTATUS(status) == 0, "status=0x%x", status);
    munmap(other, BYTES);
    close(go[0]);
    close(go[1]);
}

static long long best_mprotect(char *m)
{
    long long best = 1LL << 62;
    for (int r = 0; r < ROUNDS; r++) {
        long long t0 = now_ns();
        mprotect(m, BYTES, PROT_READ);
        mprotect(m, BYTES, PROT_READ | PROT_WRITE);
        long long t = (now_ns() - t0) / 2;
        if (t < best)
            best = t;
    }
    return best;
}

static long long best_munmap(void)
{
    long long best = 1LL << 62;
    for (int r = 0; r < ROUNDS; r++) {
        char *m = map_touched();
        long long t0 = now_ns();
        munmap(m, BYTES);
        long long t = now_ns() - t0;
        if (t < best)
            best = t;
    }
    return best;
}

static long long best_fork(void)
{
    long long best = 1LL << 62;
    for (int r = 0; r < ROUNDS; r++) {
        long long t0 = now_ns();
        pid_t pid = fork();
        if (pid == 0)
            _exit(0);
        waitpid(pid, 0, 0);
        long long t = now_ns() - t0;
        if (t < best)
            best = t;
    }
    return best;
}

static void *spin(void *arg)
{
    (void)arg;
    while (!stop)
        __builtin_ia32_pause();
    return 0;
}

static void check_speed(const char *name, long long ns, long long unit, int limit)
{
    CHECK(name, ns <= unit * limit, "%lld ns is %lld calibration loops, limit %d", ns, ns / unit, limit);
}

int main(void)
{
    struct sigaction sa = { 0 };
    /* without SA_SIGINFO Osum resets the handler after one caught fault */
    sa.sa_sigaction = on_fault;
    sa.sa_flags = SA_SIGINFO;
    sigaction(SIGSEGV, &sa, 0);
    long long unit = calibrate();
    char *m = map_touched();
    check_protect(m);
    check_hole();
    check_fork(m);
    check_munmap_shared();
    check_speed("speed_mprotect", best_mprotect(m), unit, MAX_MPROTECT);
    check_speed("speed_munmap", best_munmap(), unit, MAX_MUNMAP);
    check_speed("speed_fork", best_fork(), unit, MAX_FORK);
    pthread_t t[SPINNERS];
    for (int i = 0; i < SPINNERS; i++)
        pthread_create(&t[i], 0, spin, 0);
    check_speed("speed_fork_spinners", best_fork(), unit, MAX_FORK_SPINNERS);
    stop = 1;
    for (int i = 0; i < SPINNERS; i++)
        pthread_join(t[i], 0);
    return 0;
}
