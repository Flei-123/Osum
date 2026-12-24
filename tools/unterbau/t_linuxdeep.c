/* SPDX-License-Identifier: GPL-2.0-only
 * Results and priorities: docs/LINUX-GAPS-2026-12.md
 * t_linuxdeep.c -- second look at the answers of t_linuxsurface that need a number or a proof of effect. */
#define TNAME "linuxdeep"
#include "t.h"
#include <fcntl.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/timerfd.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <pthread.h>
#define DIRW "/tmp/lxd"

static int can_write_at(int64_t off) {
    int f = open(DIRW "/max", O_CREAT | O_TRUNC | O_RDWR, 0644);
    int ok = f >= 0 && pwrite(f, "x", 1, off) == 1;
    close(f); unlink(DIRW "/max"); return ok;
}
static int can_map_shared(size_t n) {
    int f = open(DIRW "/map", O_CREAT | O_TRUNC | O_RDWR, 0644);
    if (f < 0 || ftruncate(f, n)) { close(f); return 0; }
    void *p = mmap(0, n, PROT_READ | PROT_WRITE, MAP_SHARED, f, 0);
    int ok = p != MAP_FAILED; if (ok) munmap(p, n);
    close(f); unlink(DIRW "/map"); return ok;
}
static int can_reserve(size_t n) { void *p = mmap(0, n, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0); if (p == MAP_FAILED) return 0; munmap(p, n); return 1; }
static volatile uint64_t cnt[4]; static volatile int stop;
static void *spin(void *a) { long i = (long)a; while (!stop) cnt[i]++; return 0; }

int main(void)
{
    mkdir(DIRW, 0755);
    int64_t lo = 0, hi = 1LL << 45;
    while (hi - lo > 4096) { int64_t m = (lo + hi) / 2; if (can_write_at(m)) lo = m; else hi = m; }
    PASS("max_file", "bytes=%lld (%lld MiB) errno=%d", (long long)lo, (long long)(lo >> 20), errno);
    size_t a = 4096, b = 1UL << 33;
    while (b - a > 4096) { size_t m = ((a + b) / 2) & ~4095UL; if (can_map_shared(m)) a = m; else b = m; }
    PASS("max_shared_map", "bytes=%zu (%zu KiB)", a, a >> 10);
    a = 1 << 20; b = 1UL << 46;
    while (b - a > (1 << 20)) { size_t m = ((a + b) / 2) & ~4095UL; if (can_reserve(m)) a = m; else b = m; }
    PASS("max_reserve", "GiB=%zu", a >> 30);

    int f = open(DIRW "/co", O_CREAT | O_TRUNC | O_RDWR, 0644); (void)!pwrite(f, "0000", 4, 0); (void)!ftruncate(f, 4096);
    char *p = mmap(0, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, f, 0); char c[5] = "";
    p[0] = 'M'; (void)!pread(f, c, 4, 0); CHECK("store_visible_to_read", c[0] == 'M', "read() sees %s", c);
    (void)!pwrite(f, "W", 1, 1); CHECK("write_visible_to_map", p[1] == 'W', "map sees %.4s", p);
    munmap(p, 4096); (void)!pread(f, c, 4, 0); CHECK("no_lost_write", c[1] == 'W', "after munmap file=%s: the write() is lost", c);

    int st; pid_t k;
    k = syscall(SYS_clone, 0x20000000 | SIGCHLD, 0, 0, 0, 0); if (k == 0) _exit(getpid() == 1 ? 1 : 2); waitpid(k, &st, 0);
    CHECK("newpid_effect", WEXITSTATUS(st) == 1, "clone(NEWPID) succeeds, child is not pid 1");
    k = syscall(SYS_clone, 0x20000 | SIGCHLD, 0, 0, 0, 0); if (k == 0) _exit(0); waitpid(k, &st, 0);
    struct stat s1, s2; int r1 = stat("/proc/self/ns/mnt", &s1);
    int pf[2]; (void)!pipe(pf); k = syscall(SYS_clone, 0x20000 | SIGCHLD, 0, 0, 0, 0); if (k == 0) { stat("/proc/self/ns/mnt", &s2); (void)!write(pf[1], &s2.st_ino, 8); _exit(0); }
    ino_t i2 = 0; (void)!read(pf[0], &i2, 8); waitpid(k, &st, 0); CHECK("newns_effect", r1 == 0 && i2 != s1.st_ino, "clone(NEWNS) succeeds, same namespace");
    k = syscall(SYS_clone, 0x4000000 | SIGCHLD, 0, 0, 0, 0); if (k == 0) { syscall(SYS_sethostname, "leak", 4); _exit(0); } waitpid(k, &st, 0);
    struct utsname u; uname(&u); CHECK("newuts_effect", strcmp(u.nodename, "leak"), "clone(NEWUTS) child changed OUR hostname");

    close(open(DIRW "/h1", O_CREAT | O_RDWR, 0644)); unlink(DIRW "/h2"); errno = 0; int lr = link(DIRW "/h1", DIRW "/h2"); int le = errno; struct stat h; stat(DIRW "/h1", &h);
    CHECK("hardlink_nlink", lr == 0 && h.st_nlink == 2, "link=%d errno=%d nlink=%d", lr, le, (int)h.st_nlink);
    k = fork(); if (k == 0) _exit(7); int pfd = syscall(434, k, 0); siginfo_t si = {0}; errno = 0; int wr = waitid(3, pfd, &si, WEXITED); CHECK("waitid_pidfd", wr == 0 && si.si_status == 7, "r=%d errno=%d status=%d", wr, errno, si.si_status);
    k = fork(); if (k == 0) _exit(7); usleep(20000); memset(&si, 0, sizeof si); wr = waitid(P_PID, k, &si, WEXITED); CHECK("waitid_pid", wr == 0 && si.si_status == 7, "r=%d status=%d", wr, si.si_status);

    int t = timerfd_create(CLOCK_MONOTONIC, 0); struct itimerspec it = {{0, 4000000}, {0, 4000000}}; struct timespec x, y; uint64_t v, sum = 0, wakes = 0;
    timerfd_settime(t, 0, &it, 0); clock_gettime(CLOCK_MONOTONIC, &x); while (sum < 100) { (void)!read(t, &v, 8); sum += v; wakes++; } clock_gettime(CLOCK_MONOTONIC, &y);
    PASS("timerfd_4ms_period", "100 periods: %ld ms, %d wakeups (Linux: 400 ms, 100 wakeups)", (y.tv_sec - x.tv_sec) * 1000 + (y.tv_nsec - x.tv_nsec) / 1000000, (int)wakes);
    timer_t pt; struct sigevent se = {.sigev_notify = SIGEV_SIGNAL, .sigev_signo = SIGUSR1}; sigset_t ss; sigemptyset(&ss); sigaddset(&ss, SIGUSR1); sigprocmask(SIG_BLOCK, &ss, 0);
    timer_create(CLOCK_MONOTONIC, &se, &pt); struct itimerspec it2 = {{0, 0}, {0, 1000000}}; clock_gettime(CLOCK_MONOTONIC, &x); timer_settime(pt, 0, &it2, 0); int sg; sigwait(&ss, &sg); clock_gettime(CLOCK_MONOTONIC, &y);
    PASS("posix_timer_1ms", "%ld us", (y.tv_sec - x.tv_sec) * 1000000 + (y.tv_nsec - x.tv_nsec) / 1000);
    PASS("cpus", "online=%ld", sysconf(_SC_NPROCESSORS_ONLN));
    struct sched_param sp = {.sched_priority = 10}; int fr = syscall(SYS_sched_setscheduler, 0, 1, &sp); PASS("sched_fifo", "r=%d errno=%d get=%ld", fr, errno, syscall(SYS_sched_getscheduler, 0));
    pthread_t th; for (long i = 0; i < 2; i++) pthread_create(&th, 0, spin, (void *)i); sleep(1); stop = 1; PASS("two_spinners", "a=%llu b=%llu", (unsigned long long)cnt[0], (unsigned long long)cnt[1]);
    PASS("end"); return 0;
}
