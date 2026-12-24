/* SPDX-License-Identifier: GPL-2.0-only
 * Results and priorities: docs/LINUX-GAPS-2026-12.md
 * t_linuxdeep.c -- second look at the answers of t_linuxsurface that need a number or a proof of effect. */
#define TNAME "linuxdeep"
#include "t.h"
#include <fcntl.h>
#include <poll.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/inotify.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/time.h>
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

static long ms_since(const struct timespec *x) {
    struct timespec y; clock_gettime(CLOCK_MONOTONIC, &y);
    return (y.tv_sec - x->tv_sec) * 1000 + (y.tv_nsec - x->tv_nsec) / 1000000;
}

/* Every CLONE_NEW* either fails or really isolates: a child in the parent's namespace is a lie a sandbox trusts. */
static void namespaces_not_faked(void) {
    static const struct { const char *ns; long flag; } kinds[] = {
        {"mnt", 0x20000}, {"cgroup", 0x2000000}, {"uts", 0x4000000}, {"ipc", 0x8000000},
        {"user", 0x10000000}, {"pid", 0x20000000}, {"net", 0x40000000}};
    for (size_t i = 0; i < sizeof kinds / sizeof *kinds; i++) {
        char path[64], name[64]; struct stat mine, theirs; ino_t child = 0; int pf[2], st;
        snprintf(path, sizeof path, "/proc/self/ns/%s", kinds[i].ns); snprintf(name, sizeof name, "new%s_not_faked", kinds[i].ns);
        memset(&mine, 0, sizeof mine); stat(path, &mine); (void)!pipe(pf); errno = 0;
        pid_t k = syscall(SYS_clone, kinds[i].flag | SIGCHLD, 0, 0, 0, 0);
        if (k == 0) { ino_t ino = stat(path, &theirs) ? 0 : theirs.st_ino; (void)!write(pf[1], &ino, sizeof ino); _exit(0); }
        int e = errno;
        if (k > 0) { (void)!read(pf[0], &child, sizeof child); waitpid(k, &st, 0); }
        close(pf[0]); close(pf[1]);
        CHECK(name, k < 0 ? (e == EINVAL || e == EPERM) : child != mine.st_ino, "clone r=%d errno=%d", (int)k, e);
    }
}

static void *thread_chdir(void *a) { (void)!chdir("/proc"); umask(027); return a; }
static volatile int own_fs_ok;
static void *thread_unshare(void *a) { own_fs_ok = unshare(CLONE_FS) == 0 && chdir("/") == 0; return a; }

static void clone_sharing(void) {
    char cwd[256] = ""; int st; pthread_t th;
    (void)!chdir("/"); umask(022);
    pid_t k = syscall(SYS_clone, CLONE_FS | SIGCHLD, 0, 0, 0, 0);
    if (k == 0) { (void)!chdir("/tmp"); umask(077); _exit(0); }
    waitpid(k, &st, 0); (void)!getcwd(cwd, sizeof cwd); mode_t mask = umask(022);
    CHECK("clone_fs_shared", strcmp(cwd, "/tmp") == 0 && mask == 077, "cwd=%s umask=%o", cwd, mask);
    pthread_create(&th, 0, thread_chdir, 0); pthread_join(th, 0); (void)!getcwd(cwd, sizeof cwd); mask = umask(022);
    CHECK("thread_fs_shared", strcmp(cwd, "/proc") == 0 && mask == 027, "cwd=%s umask=%o", cwd, mask);
    pthread_create(&th, 0, thread_unshare, 0); pthread_join(th, 0); (void)!getcwd(cwd, sizeof cwd);
    CHECK("unshare_fs_private", own_fs_ok && strcmp(cwd, "/proc") == 0, "ok=%d cwd=%s", own_fs_ok, cwd);
    k = fork();
    if (k == 0) { (void)!chdir("/"); _exit(0); }
    waitpid(k, &st, 0); (void)!getcwd(cwd, sizeof cwd);
    CHECK("fork_fs_private", strcmp(cwd, "/proc") == 0, "cwd=%s", cwd);
    (void)!chdir("/");
    /* a shared descriptor table outside a thread group: either real or refused */
    errno = 0; k = syscall(SYS_clone, CLONE_FILES | SIGCHLD, 0, 0, 0, 0);
    if (k == 0) { dup2(1, 77); _exit(0); }
    int e = errno; if (k > 0) waitpid(k, &st, 0);
    CHECK("clone_files_not_faked", k < 0 ? e == EINVAL : fcntl(77, F_GETFD) >= 0, "clone r=%d errno=%d", (int)k, e);
    close(77);
}

static void clone_pidfd(void) {
    int pfd = -1, ptid = 0; siginfo_t si = {0};
    pid_t k = syscall(SYS_clone, CLONE_PIDFD | SIGCHLD, 0, &pfd, 0, 0);
    if (k == 0) { usleep(20000); _exit(9); }
    struct pollfd q = {pfd, POLLIN, 0}; int early = poll(&q, 1, 0), ready = poll(&q, 1, 2000), fl = fcntl(pfd, F_GETFD);
    int wr = waitid(3, pfd, &si, WEXITED);
    CHECK("clone_pidfd", k > 0 && pfd >= 0 && (fl & FD_CLOEXEC) && early == 0 && ready == 1 && wr == 0 && si.si_status == 9,
          "pid=%d pidfd=%d flags=%d early=%d ready=%d waitid=%d status=%d", (int)k, pfd, fl, early, ready, wr, si.si_status);
    close(pfd); errno = 0; k = syscall(SYS_clone, CLONE_PIDFD | CLONE_PARENT_SETTID | SIGCHLD, 0, &ptid, 0, 0);
    if (k == 0) _exit(0);
    CHECK("clone_pidfd_settid_refused", k < 0 && errno == EINVAL, "r=%d errno=%d", (int)k, errno);
}

static void timers(void) {
    struct timespec x; uint64_t v, sum = 0, wakes = 0; long ms;
    int t = timerfd_create(CLOCK_MONOTONIC, 0); struct itimerspec it = {{0, 4000000}, {0, 4000000}}, off = {{0, 0}, {0, 0}};
    timerfd_settime(t, 0, &it, 0); clock_gettime(CLOCK_MONOTONIC, &x);
    while (sum < 100) { (void)!read(t, &v, 8); sum += v; wakes++; }
    ms = ms_since(&x);
    CHECK("timerfd_4ms_period", ms >= 390 && ms <= 520 && wakes >= 80, "100 periods: %ld ms, %d wakeups", ms, (int)wakes);

    /* a fast timer must not speed up the tick clock that long sleeps count in */
    struct timespec one = {1, 0}; clock_gettime(CLOCK_MONOTONIC, &x); nanosleep(&one, 0); ms = ms_since(&x);
    CHECK("sleep_beside_fast_timer", ms >= 990 && ms <= 1200, "nanosleep(1 s) took %ld ms", ms);
    timerfd_settime(t, 0, &off, 0); close(t);

    int r = timerfd_create(CLOCK_REALTIME, 0); struct itimerspec at = {{0, 0}, {0, 0}};
    clock_gettime(CLOCK_REALTIME, &at.it_value); at.it_value.tv_nsec += 50000000;
    if (at.it_value.tv_nsec >= 1000000000) { at.it_value.tv_sec++; at.it_value.tv_nsec -= 1000000000; }
    clock_gettime(CLOCK_MONOTONIC, &x); timerfd_settime(r, TFD_TIMER_ABSTIME, &at, 0);
    struct pollfd q = {r, POLLIN, 0}; int ready = poll(&q, 1, 2000); ms = ms_since(&x);
    CHECK("timerfd_realtime_abstime", ready == 1 && ms >= 45 && ms <= 150, "ready=%d after %ld ms", ready, ms);
    close(r);

    timer_t pt; struct sigevent se = {.sigev_notify = SIGEV_SIGNAL, .sigev_signo = SIGUSR1}; sigset_t ss; int sg;
    sigemptyset(&ss); sigaddset(&ss, SIGUSR1); sigaddset(&ss, SIGALRM); sigprocmask(SIG_BLOCK, &ss, 0);
    timer_create(CLOCK_MONOTONIC, &se, &pt); struct itimerspec once = {{0, 0}, {0, 1000000}};
    clock_gettime(CLOCK_MONOTONIC, &x); timer_settime(pt, 0, &once, 0); sigwait(&ss, &sg); ms = ms_since(&x);
    CHECK("posix_timer_1ms", sg == SIGUSR1 && ms <= 5, "signal %d after %ld ms", sg, ms);
    clock_gettime(CLOCK_MONOTONIC, &x); timer_settime(pt, 0, &it, 0);
    for (int i = 0; i < 100; i += 1 + timer_getoverrun(pt)) sigwait(&ss, &sg);
    ms = ms_since(&x); timer_delete(pt);
    CHECK("posix_timer_4ms_period", ms >= 390 && ms <= 520, "100 periods: %ld ms", ms);

    struct itimerval iv = {{0, 0}, {0, 5000}}, left;
    /* the periodic timer above may have fired once more before it was deleted */
    sigset_t stale; sigemptyset(&stale); sigaddset(&stale, SIGUSR1); struct timespec none = {0, 0}; while (sigtimedwait(&stale, 0, &none) > 0) {}
    clock_gettime(CLOCK_MONOTONIC, &x); setitimer(ITIMER_REAL, &iv, 0); sigwait(&ss, &sg); ms = ms_since(&x);
    CHECK("itimer_5ms", sg == SIGALRM && ms >= 5 && ms <= 9, "signal %d after %ld ms", sg, ms);
    alarm(5); getitimer(ITIMER_REAL, &left); unsigned rest = alarm(0);
    CHECK("alarm_left", rest == 5 && left.it_value.tv_sec == 4, "alarm=%u itimer=%ld.%06ld", rest, (long)left.it_value.tv_sec, (long)left.it_value.tv_usec);
}

static void inotify_long_name(void) {
    char name[201], path[256], buf[4096] __attribute__((aligned(8)));
    memset(name, 'n', 200); name[200] = 0;
    mkdir(DIRW "/in", 0755); int in = inotify_init1(IN_NONBLOCK); inotify_add_watch(in, DIRW "/in", IN_CREATE | IN_DELETE);
    snprintf(path, sizeof path, DIRW "/in/%s", name); close(open(path, O_CREAT | O_RDWR, 0644)); unlink(path);
    ssize_t r = read(in, buf, sizeof buf); int seen = 0, bad = 0;
    for (ssize_t at = 0; at < r; ) {
        struct inotify_event *e = (void *)(buf + at);
        seen++; bad += strcmp(e->name, name) != 0 || e->len % 16 != 0;
        at += sizeof *e + e->len;
    }
    CHECK("inotify_long_name", seen == 2 && !bad, "r=%zd events=%d wrong=%d", r, seen, bad);
    close(in); rmdir(DIRW "/in");
}

/* must run before anything else opens a socket: the first one starts the kernel's network task */
static void kernel_task_not_a_child(void) {
    int s = socket(AF_INET, SOCK_STREAM, 0); close(s); errno = 0; int w = waitpid(-1, 0, WNOHANG);
    CHECK("kernel_task_not_a_child", w == -1 && errno == ECHILD, "waitpid=%d errno=%d", w, errno);
}

int main(void)
{
    mkdir(DIRW, 0755);
    kernel_task_not_a_child();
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

    namespaces_not_faked();
    clone_sharing();
    clone_pidfd();

    pid_t k;
    close(open(DIRW "/h1", O_CREAT | O_RDWR, 0644)); unlink(DIRW "/h2"); errno = 0; int lr = link(DIRW "/h1", DIRW "/h2"); int le = errno; struct stat h; stat(DIRW "/h1", &h);
    CHECK("hardlink_nlink", lr == 0 && h.st_nlink == 2, "link=%d errno=%d nlink=%d", lr, le, (int)h.st_nlink);
    int held = open(DIRW "/h2", O_RDONLY); unlink(DIRW "/h2"); stat(DIRW "/h1", &h); nlink_t one = h.st_nlink;
    unlink(DIRW "/h1"); fstat(held, &h); close(held);
    CHECK("unlink_nlink", one == 1 && h.st_nlink == 0, "after one unlink %d, open and nameless %d", (int)one, (int)h.st_nlink);
    k = fork(); if (k == 0) _exit(7); int pfd = syscall(434, k, 0); siginfo_t si = {0}; errno = 0; int wr = waitid(3, pfd, &si, WEXITED); CHECK("waitid_pidfd", wr == 0 && si.si_status == 7, "r=%d errno=%d status=%d", wr, errno, si.si_status);
    k = fork(); if (k == 0) _exit(7); usleep(20000); memset(&si, 0, sizeof si); wr = waitid(P_PID, k, &si, WEXITED); CHECK("waitid_pid", wr == 0 && si.si_status == 7, "r=%d status=%d", wr, si.si_status);

    timers();
    inotify_long_name();
    PASS("cpus", "online=%ld", sysconf(_SC_NPROCESSORS_ONLN));
    struct sched_param sp = {.sched_priority = 10}; int fr = syscall(SYS_sched_setscheduler, 0, 1, &sp); PASS("sched_fifo", "r=%d errno=%d get=%ld", fr, errno, syscall(SYS_sched_getscheduler, 0));
    pthread_t th; for (long i = 0; i < 2; i++) pthread_create(&th, 0, spin, (void *)i); sleep(1); stop = 1; PASS("two_spinners", "a=%llu b=%llu", (unsigned long long)cnt[0], (unsigned long long)cnt[1]);
    PASS("end"); return 0;
}
