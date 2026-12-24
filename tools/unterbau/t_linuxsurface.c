/* SPDX-License-Identifier: GPL-2.0-only
 * t_linuxsurface.c -- behaviour probe of the Linux API surface desktop apps, sandboxes, containers and game runtimes use.
 * Every probe runs in its own child with a deadline, so a hang or a crash costs one line. Reference run: the same binary on Linux.
 */
#define TNAME "linuxsurface"
#include "t.h"
#include <dirent.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/inotify.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/prctl.h>
#include <sys/ptrace.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/timerfd.h>
#include <sys/uio.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <sys/xattr.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <arpa/inet.h>
#include <time.h>

#define PROBE_SECONDS 20
#define W "/tmp/lxs"

typedef void (*probe_fn)(const char *name);

static void run_probe(const char *name, probe_fn fn)
{
    pid_t pid = fork();
    if (pid == 0) {
        setpgid(0, 0);
        alarm(PROBE_SECONDS);
        errno = 0;
        fn(name);
        _exit(0);
    }
    int st = 0;
    if (pid < 0 || waitpid(pid, &st, 0) != pid) { FAIL(name, "fork/wait errno=%d", errno); return; }
    if (WIFSIGNALED(st)) FAIL(name, "%s sig=%d", WTERMSIG(st) == SIGALRM ? "HANG" : "CRASH", WTERMSIG(st));
}

#define RES(cond) do { if (cond) PASS(name); else GAP(name, "errno=%d %s", errno, strerror(errno)); } while (0)
#define P(id) static void id(const char *name)

/* ---------- namespaces and mounts ---------- */
static long ns_flag;
P(p_unshare) { RES(unshare(ns_flag) == 0); }
static const char *ns_name;
static ino_t ns_ino(void) { char b[64]; struct stat s; snprintf(b, sizeof b, "/proc/self/ns/%s", ns_name); return stat(b, &s) == 0 ? s.st_ino : 0; }
P(p_ns_clone) {
    int pf[2]; ino_t own = ns_ino(), child = 0;
    if (pipe(pf)) { RES(0); return; }
    pid_t p = syscall(SYS_clone, ns_flag | SIGCHLD, 0, 0, 0, 0);
    if (p == 0) { child = ns_ino(); (void)!write(pf[1], &child, sizeof child); _exit(0); }
    if (p < 0) { RES(0); return; }
    (void)!read(pf[0], &child, sizeof child);
    if (own && child && child != own) PASS(name); else GAP(name, "clone succeeds but the child stays in the same namespace");
}
P(p_clone_fs) {
    if (chdir("/") != 0) { FAIL(name, "chdir"); return; }
    pid_t p = syscall(SYS_clone, CLONE_FS | SIGCHLD, 0, 0, 0, 0);
    if (p == 0) { (void)!chdir("/tmp"); _exit(0); }
    if (p < 0) { RES(0); return; }
    waitpid(p, 0, 0);
    char b[256] = "";
    (void)!getcwd(b, sizeof b);
    if (strcmp(b, "/tmp") == 0) PASS(name); else GAP(name, "cwd not shared: %s", b);
}
P(p_clone_files) {
    pid_t p = syscall(SYS_clone, CLONE_FILES | SIGCHLD, 0, 0, 0, 0);
    if (p == 0) { dup2(1, 77); _exit(0); }
    if (p < 0) { RES(0); return; }
    waitpid(p, 0, 0);
    if (fcntl(77, F_GETFD) >= 0) PASS(name); else GAP(name, "fd table not shared");
}
P(p_clone_pidfd) {
    int pfd = -1;
    pid_t p = syscall(SYS_clone, CLONE_PIDFD | SIGCHLD, 0, &pfd, 0, 0);
    if (p == 0) _exit(0);
    if (p > 0 && pfd >= 0) PASS(name); else GAP(name, "pid=%d pidfd=%d errno=%d", (int)p, pfd, errno);
}
P(p_clone3) {
    uint64_t a[11] = {0};
    a[4] = SIGCHLD;
    long p = syscall(435, a, sizeof a);
    if (p == 0) _exit(0);
    RES(p > 0);
}
P(p_mount_tmpfs) { mkdir(W "/m1", 0755); RES(mount("tmpfs", W "/m1", "tmpfs", 0, "size=1m") == 0); }
P(p_mount_bind) { mkdir(W "/m2", 0755); mkdir(W "/src", 0755); RES(mount(W "/src", W "/m2", 0, MS_BIND, 0) == 0); }
P(p_mount_proc) { mkdir(W "/m3", 0755); RES(mount("proc", W "/m3", "proc", 0, 0) == 0); }
P(p_mount_overlay) {
    mkdir(W "/lo", 0755); mkdir(W "/up", 0755); mkdir(W "/wk", 0755); mkdir(W "/mg", 0755);
    RES(mount("overlay", W "/mg", "overlay", 0, "lowerdir=" W "/lo,upperdir=" W "/up,workdir=" W "/wk") == 0);
}
P(p_mount_devpts) { mkdir(W "/m4", 0755); RES(mount("devpts", W "/m4", "devpts", 0, "newinstance") == 0); }
P(p_mount_cgroup2) { mkdir(W "/m5", 0755); RES(mount("cgroup2", W "/m5", "cgroup2", 0, 0) == 0); }
P(p_mount_private) { RES(mount("none", "/", 0, MS_REC | MS_PRIVATE, 0) == 0); }
P(p_fsopen) { RES(syscall(430, "tmpfs", 0) >= 0); }
P(p_open_tree) { RES(syscall(428, AT_FDCWD, "/tmp", 1) >= 0); }
P(p_chroot) { RES(chroot("/tmp") == 0); }

/* ---------- limits ---------- */
#define NEED(n, want) do { if ((n) >= (want)) PASS(name); else GAP(name, "got %d of %d, errno=%d %s", (int)(n), (int)(want), errno, strerror(errno)); } while (0)
P(l_fds) {
    struct rlimit r = {4096, 4096};
    setrlimit(RLIMIT_NOFILE, &r);
    int n = 0;
    while (n < 4000 && open("/dev/null", O_RDONLY) >= 0) n++;
    NEED(n, 4000);
}
static void *sleeper(void *a) { pause(); return a; }
P(l_threads) {
    pthread_attr_t at; pthread_attr_init(&at); pthread_attr_setstacksize(&at, 65536);
    int n = 0; pthread_t t;
    while (n < 1000) { int e = pthread_create(&t, &at, sleeper, 0); if (e) { errno = e; break; } n++; }
    NEED(n, 1000);
}
P(l_procs) {
    static pid_t k[1000];
    int n = 0;
    while (n < 1000) { pid_t p = fork(); if (p < 0) break; if (p == 0) { pause(); _exit(0); } k[n++] = p; }
    int e = errno;
    for (int i = 0; i < n; i++) kill(k[i], SIGKILL);
    for (int i = 0; i < n; i++) waitpid(k[i], 0, 0);
    errno = e;
    NEED(n, 1000);
}
P(l_epoll) {
    int ep = epoll_create1(0), n = 0;
    while (n < 400) { int e = eventfd(0, 0); struct epoll_event ev = {.events = EPOLLIN}; if (e < 0 || epoll_ctl(ep, EPOLL_CTL_ADD, e, &ev) != 0) break; n++; }
    NEED(n, 400);
}
P(l_epoll_1000) {
    struct rlimit r = {4096, 4096}; setrlimit(RLIMIT_NOFILE, &r);
    int ep = epoll_create1(0), n = 0;
    while (n < 1000) { int e = eventfd(0, 0); struct epoll_event ev = {.events = EPOLLIN}; if (e < 0 || epoll_ctl(ep, EPOLL_CTL_ADD, e, &ev) != 0) break; n++; }
    NEED(n, 1000);
}
static void many_sockets(const char *name, int dom, int type, int want) {
    int n = 0;
    while (n < want && socket(dom, type, 0) >= 0) n++;
    NEED(n, want);
}
P(l_unix_socks) { many_sockets(name, AF_UNIX, SOCK_STREAM, 400); }
P(l_udp_socks) { many_sockets(name, AF_INET, SOCK_DGRAM, 400); }
P(l_tcp_socks) { many_sockets(name, AF_INET, SOCK_STREAM, 400); }
P(l_tcp_conns) {
    struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons(8107), .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
    int l = socket(AF_INET, SOCK_STREAM, 0), n = 0;
    if (bind(l, (void *)&a, sizeof a) || listen(l, 8)) { GAP(name, "listen errno=%d", errno); return; }
    while (n < 100) { int c = socket(AF_INET, SOCK_STREAM, 0); if (connect(c, (void *)&a, sizeof a) || accept(l, 0, 0) < 0) break; n++; }
    NEED(n, 100);
}
P(l_rlimit_nofile) {
    struct rlimit r, low = {64, 4096};
    if (getrlimit(RLIMIT_NOFILE, &r) || r.rlim_cur != 1024 || r.rlim_max != 4096) { GAP(name, "cur=%ld max=%ld", (long)r.rlim_cur, (long)r.rlim_max); return; }
    setrlimit(RLIMIT_NOFILE, &low);
    int n = 0;
    while (n < 200 && open("/dev/null", O_RDONLY) >= 0) n++;
    if (n < 64 && errno == EMFILE) PASS(name); else GAP(name, "opened %d, errno=%d", n, errno);
}
#define WAITV_PER_THREAD 128
#define WAITV_THREADS 12
/* All threads queue at once, more addresses than the old system-wide pool of 1024; a queued waiter times out. */
static void *waitv_until_timeout(void *unused) {
    static __thread uint32_t words[WAITV_PER_THREAD];
    struct { uint64_t val, addr; uint32_t fl, r; } w[WAITV_PER_THREAD];
    for (int i = 0; i < WAITV_PER_THREAD; i++) w[i] = (typeof(w[0])){0, (uintptr_t)&words[i], 2 | 128, 0};
    struct timespec until;
    clock_gettime(CLOCK_MONOTONIC, &until);
    until.tv_sec += 2;
    long r = syscall(449, w, WAITV_PER_THREAD, 0, &until, CLOCK_MONOTONIC);
    return (void *)(uintptr_t)(r == -1 && errno == ETIMEDOUT);
}
P(l_waitv_waiters) {
    pthread_t t[WAITV_THREADS];
    int started = 0, queued = 0;
    while (started < WAITV_THREADS && pthread_create(&t[started], 0, waitv_until_timeout, 0) == 0) started++;
    for (int i = 0; i < started; i++) { void *ok = 0; pthread_join(t[i], &ok); queued += ok != 0; }
    NEED(queued, WAITV_THREADS);
}
#define UNIX_NAMES 300
static socklen_t abstract_name(struct sockaddr_un *a, int i) {
    memset(a, 0, sizeof *a);
    a->sun_family = AF_UNIX;
    return offsetof(struct sockaddr_un, sun_path) + 1 + sprintf(a->sun_path + 1, "lx3-name-%d", i);
}
/* One accepted connection per listener; both address reads must answer and closing must not touch any bound name. */
static int meet_once(int listener, int i, int *named) {
    struct sockaddr_un a, got = {0};
    socklen_t len = abstract_name(&a, i), got_len = sizeof got;
    int c = socket(AF_UNIX, SOCK_STREAM, 0), ok = 0;
    if (connect(c, (void *)&a, len) == 0) {
        int s = accept(listener, (void *)&got, &got_len);
        got_len = sizeof got;
        ok = s >= 0 && getsockname(s, (void *)&got, &got_len) == 0;
        *named += ok && got_len == len && memcmp(&got, &a, len) == 0;
        close(s);
    }
    close(c);
    return ok;
}
P(l_unix_names) {
    static int l[UNIX_NAMES];
    int bound = 0, met = 0, named = 0;
    for (; bound < UNIX_NAMES; bound++) {
        struct sockaddr_un a;
        socklen_t len = abstract_name(&a, bound);
        l[bound] = socket(AF_UNIX, SOCK_STREAM, 0);
        if (bind(l[bound], (void *)&a, len) || listen(l[bound], 4)) break;
    }
    for (int round = 0; round < 2; round++)
        for (int i = 0; i < bound; i++) met += meet_once(l[i], i, &named);
    if (bound == UNIX_NAMES && met == 2 * bound && named == 2 * bound) PASS(name);
    else GAP(name, "bound %d met %d named %d, errno=%d", bound, met, named, errno);
}
P(l_pipes) { int n = 0, f[2]; while (n < 240 && pipe(f) == 0) n++; NEED(n, 240); }
P(l_pipe_size) { int f[2]; if (pipe(f)) { RES(0); return; } int r = fcntl(f[1], 1031, 1 << 20); NEED(r, 1 << 20); }
P(l_inotify_watches) {
    int in = inotify_init1(IN_NONBLOCK), n = 0; char b[128];
    mkdir(W "/iw", 0755);
    while (n < 300) { snprintf(b, sizeof b, W "/iw/d%d", n); if (mkdir(b, 0755) && errno != EEXIST) break; if (inotify_add_watch(in, b, IN_ALL_EVENTS) < 0) break; n++; }
    NEED(n, 300);
}
P(l_inotify_longpath) {
    char b[400] = W; for (int i = 0; i < 6; i++) { strcat(b, "/a-directory-name-0123"); mkdir(b, 0755); }
    int in = inotify_init1(IN_NONBLOCK); RES(inotify_add_watch(in, b, IN_ALL_EVENTS) >= 0);
}
P(l_inotify_longname) {
    mkdir(W "/in", 0755); int in = inotify_init1(0); inotify_add_watch(in, W "/in", IN_CREATE);
    const char *f = "a-long-file-name-with-more-than-sixteen-letters.json"; char pbuf[200];
    snprintf(pbuf, sizeof pbuf, W "/in/%s", f); close(open(pbuf, O_CREAT | O_WRONLY, 0644));
    char b[4096]; ssize_t r = read(in, b, sizeof b); struct inotify_event *e = (void *)b;
    if (r > 0 && e->len && strcmp(e->name, f) == 0) PASS(name); else GAP(name, "r=%d name=%.60s", (int)r, r > 0 && e->len ? e->name : "-");
}
P(l_name_255) { char b[400] = W "/"; size_t l = strlen(b); memset(b + l, 'n', 255); b[l + 255] = 0; int f = open(b, O_CREAT | O_WRONLY, 0644); RES(f >= 0); }
P(l_name_120) { char b[400] = W "/"; size_t l = strlen(b); memset(b + l, 'm', 120); b[l + 120] = 0; int f = open(b, O_CREAT | O_WRONLY, 0644); RES(f >= 0); }
P(l_path_3000) {
    static char b[4096] = W; int ok = 1;
    while (strlen(b) < 3000 && ok) { strcat(b, "/pppppppppppppppppppppppppppppppppppppppppppppppppp"); ok = mkdir(b, 0755) == 0 || errno == EEXIST; }
    if (ok) PASS(name); else GAP(name, "at %d errno=%d %s", (int)strlen(b), errno, strerror(errno));
}
P(l_ptimers) { int n = 0; timer_t t; struct sigevent s = {.sigev_notify = SIGEV_NONE}; while (n < 200 && timer_create(CLOCK_MONOTONIC, &s, &t) == 0) n++; NEED(n, 200); }
P(l_vmas) {
    int n = 0; char *base = mmap(0, 20000 * 4096L, PROT_READ, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    if (base == MAP_FAILED) { RES(0); return; }
    while (n < 9000 && mprotect(base + n * 8192L, 4096, PROT_READ | PROT_WRITE) == 0) n++;
    NEED(n, 9000);
}
P(l_groups) { gid_t g[64]; for (int i = 0; i < 64; i++) g[i] = 1000 + i; RES(syscall(SYS_setgroups, 64, g) == 0); }
P(l_cpus) { cpu_set_t s; CPU_ZERO(&s); int r = sched_getaffinity(0, sizeof s, &s); if (r == 0) PASS(name, "cpus=%d", CPU_COUNT(&s)); else RES(0); }
P(l_file_5g) {
    int f = open(W "/big", O_CREAT | O_RDWR, 0644);
    int ok = f >= 0 && ftruncate(f, 5LL << 30) == 0 && pwrite(f, "x", 1, (5LL << 30) - 1) == 1; int e = errno; unlink(W "/big"); errno = e; RES(ok);
}
P(l_unix_dgram_64k) { int s[2]; static char b[65000]; if (socketpair(AF_UNIX, SOCK_DGRAM, 0, s)) { RES(0); return; } RES(send(s[0], b, sizeof b, MSG_DONTWAIT) == (ssize_t)sizeof b); }
P(l_unix_seq_64k) { int s[2]; static char b[65000]; if (socketpair(AF_UNIX, SOCK_SEQPACKET, 0, s)) { RES(0); return; } RES(send(s[0], b, sizeof b, MSG_DONTWAIT) == (ssize_t)sizeof b); }

/* ---------- memory ---------- */
static void reserve(const char *name, size_t n) { void *p = mmap(0, n, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0); RES(p != MAP_FAILED); }
P(m_reserve_4g) { reserve(name, 4UL << 30); }
P(m_reserve_64g) { reserve(name, 64UL << 30); }
P(m_reserve_1t) { reserve(name, 1UL << 40); }
P(m_reserve_16t) { reserve(name, 1UL << 44); }
static void fixed_at(const char *name, uintptr_t at) {
    void *p = mmap((void *)at, 65536, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | 0x100000, -1, 0);
    if (p == (void *)at) { *(volatile char *)p = 1; PASS(name); } else GAP(name, "p=%p errno=%d %s", p, errno, strerror(errno));
}
P(m_fixed_low) { fixed_at(name, 0x110000); }
P(m_fixed_2g) { fixed_at(name, 0x7ffe0000); }
P(m_fixed_8g) { fixed_at(name, 0x200000000); }
P(m_fixed_high) { fixed_at(name, 0x600000000000); }
P(m_shared_file_64m) {
    int f = open(W "/shf", O_CREAT | O_RDWR, 0644); size_t n = 64 << 20;
    if (ftruncate(f, n)) { RES(0); return; }
    char *p = mmap(0, n, PROT_READ | PROT_WRITE, MAP_SHARED, f, 0);
    if (p == MAP_FAILED) { RES(0); unlink(W "/shf"); return; }
    p[n - 1] = 'z'; char c = 0; (void)!pread(f, &c, 1, n - 1); unlink(W "/shf");
    if (c == 'z') PASS(name); else GAP(name, "write through mapping not visible to read()");
}
P(m_shared_file_coherent) {
    int f = open(W "/shc", O_CREAT | O_RDWR, 0644); (void)!ftruncate(f, 4096);
    char *p = mmap(0, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, f, 0); if (p == MAP_FAILED) { RES(0); return; }
    p[0] = 'a'; (void)!pwrite(f, "b", 1, 0); if (p[0] == 'b') PASS(name); else GAP(name, "write() not visible in mapping");
}
P(m_hugetlb) { void *p = mmap(0, 2 << 20, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_HUGETLB, -1, 0); RES(p != MAP_FAILED); }
P(m_thp) { void *p = mmap(0, 8 << 20, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); RES(madvise(p, 8 << 20, MADV_HUGEPAGE) == 0); }
P(m_madv_free) { void *p = mmap(0, 1 << 20, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); RES(madvise(p, 1 << 20, 8) == 0); }
P(m_mremap_dontunmap) { void *p = mmap(0, 65536, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); void *q = mremap(p, 65536, 65536, MREMAP_MAYMOVE | 4, 0); RES(q != MAP_FAILED); }
P(m_userfaultfd) { RES(syscall(SYS_userfaultfd, 0) >= 0); }
P(m_pkey) { RES(syscall(330, 0, 0) >= 0); }
P(m_mseal) { void *p = mmap(0, 4096, PROT_READ, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); RES(syscall(462, p, 4096, 0) == 0); }
P(m_memfd_secret) { RES(syscall(447, 0) >= 0); }
P(m_growsdown) { void *p = mmap(0, 8192, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_GROWSDOWN | MAP_STACK, -1, 0); RES(p != MAP_FAILED); }

/* ---------- threads, futex, time ---------- */
P(f_lock_pi) { static uint32_t u; RES(syscall(SYS_futex, &u, 6 | 128, 0, 0, 0, 0) == 0); }
P(f_requeue) { static uint32_t u, v; RES(syscall(SYS_futex, &u, 4 | 128, 0, 1, &v, 0) == 0); }
P(f_waitv) {
    static uint32_t u; struct { uint64_t val, addr; uint32_t fl, r; } w = {1, (uintptr_t)&u, 2, 0};
    long r = syscall(449, &w, 1, 0, 0, 0); if (r == -1 && errno == EAGAIN) PASS(name); else RES(0);
}
P(f_rseq) { static char rs[64] __attribute__((aligned(32))); RES(syscall(334, rs, 32, 0, 0x53053053) == 0); }
P(f_membarrier) { RES(syscall(324, 0, 0, 0) > 0); }
P(f_io_uring) { char par[120] = {0}; RES(syscall(425, 8, par) >= 0); }
P(f_sched_fifo) { struct sched_param s = {.sched_priority = 10}; RES(syscall(SYS_sched_setscheduler, 0, 1, &s) == 0 && syscall(SYS_sched_getscheduler, 0) == 1); }
P(f_sched_idle) { struct sched_param s = {0}; RES(syscall(SYS_sched_setscheduler, 0, 5, &s) == 0 && syscall(SYS_sched_getscheduler, 0) == 5); }
static long us_since(struct timespec *a) { struct timespec b; clock_gettime(CLOCK_MONOTONIC, &b); return (b.tv_sec - a->tv_sec) * 1000000L + (b.tv_nsec - a->tv_nsec) / 1000; }
#define TIMED(limit_us, body) do { long best = 1 << 30; for (int k = 0; k < 20; k++) { struct timespec a; clock_gettime(CLOCK_MONOTONIC, &a); body; long u = us_since(&a); if (u < best) best = u; } \
    if (best <= (limit_us)) PASS(name, "best=%ldus", best); else GAP(name, "best=%ldus want<=%dus", best, (int)(limit_us)); } while (0)
P(t_nanosleep_1ms) { struct timespec s = {0, 1000000}; TIMED(2000, nanosleep(&s, 0)); }
P(t_nanosleep_100us) { struct timespec s = {0, 100000}; TIMED(500, nanosleep(&s, 0)); }
P(t_poll_1ms) { TIMED(3000, poll(0, 0, 1)); }
P(t_timerfd_1ms) { int t = timerfd_create(CLOCK_MONOTONIC, 0); uint64_t v; struct itimerspec i = {{0, 0}, {0, 1000000}}; TIMED(2000, { timerfd_settime(t, 0, &i, 0); (void)!read(t, &v, 8); }); }
P(t_futex_1ms) { static uint32_t u; struct timespec s = {0, 1000000}; TIMED(2000, syscall(SYS_futex, &u, 128, 0, &s, 0, 0)); }
P(t_epoll_1ms) { int e = epoll_create1(0); struct epoll_event ev; TIMED(3000, epoll_wait(e, &ev, 1, 1)); }

/* ---------- files ---------- */
P(o_tmpfile) { RES(open(W, O_TMPFILE | O_RDWR, 0600) >= 0); }
P(o_direct) { void *b; if (posix_memalign(&b, 4096, 4096)) return; int f = open(W "/od", O_CREAT | O_RDWR | O_DIRECT, 0644); RES(f >= 0 && write(f, b, 4096) == 4096); }
P(o_punch) { int f = open(W "/ph", O_CREAT | O_RDWR, 0644); (void)!ftruncate(f, 65536); RES(syscall(SYS_fallocate, f, 3, 0L, 4096L) == 0); }
P(o_seek_hole) { int f = open(W "/sh", O_CREAT | O_RDWR, 0644); (void)!ftruncate(f, 1 << 20); (void)!pwrite(f, "x", 1, 0); off_t h = lseek(f, 0, SEEK_HOLE); if (h > 0 && h < (1 << 20)) PASS(name); else GAP(name, "hole=%ld errno=%d", (long)h, errno); }
P(o_copy_range) { int a = open("/bin/t_linuxsurface", O_RDONLY); if (a < 0) a = open("/proc/self/exe", O_RDONLY); int b = open(W "/cr", O_CREAT | O_RDWR, 0644); RES(syscall(326, a, 0, b, 0, 4096, 0) == 4096); }
P(o_ficlone) { int a = open(W "/cr", O_RDONLY), b = open(W "/cr2", O_CREAT | O_RDWR, 0644); RES(ioctl(b, 0x40049409, a) == 0); }
P(o_exchange) { close(open(W "/x1", O_CREAT | O_RDWR, 0644)); close(open(W "/x2", O_CREAT | O_RDWR, 0644)); RES(syscall(SYS_renameat2, AT_FDCWD, W "/x1", AT_FDCWD, W "/x2", 2) == 0); }
P(o_ofd_lock) { int f = open(W "/ol", O_CREAT | O_RDWR, 0644); struct flock l = {.l_type = F_WRLCK}; RES(fcntl(f, 37, &l) == 0); }
P(o_lease) { int f = open(W "/le", O_CREAT | O_RDWR, 0644); RES(fcntl(f, 1024, F_WRLCK) == 0); }
P(o_xattr_user) { close(open(W "/xa", O_CREAT | O_RDWR, 0644)); char b[8]; RES(setxattr(W "/xa", "user.a", "1", 1, 0) == 0 && getxattr(W "/xa", "user.a", b, 8) == 1); }
P(o_name_to_handle) { char h[160] = {0}; *(uint32_t *)h = 128; int m; RES(syscall(303, AT_FDCWD, "/tmp", h, &m, 0) == 0); }
P(o_statx_btime) { char b[256] = {0}; long r = syscall(332, AT_FDCWD, "/tmp", 0, 0xfff, b); if (r == 0 && (*(uint32_t *)b & 0x800)) PASS(name); else GAP(name, "r=%ld mask=%x", r, *(uint32_t *)b); }
P(o_mknod_fifo) { RES(mkfifo(W "/ff", 0644) == 0 || errno == EEXIST); }
P(o_hardlink) { close(open(W "/h1", O_CREAT | O_RDWR, 0644)); unlink(W "/h2"); struct stat s; RES(link(W "/h1", W "/h2") == 0 && stat(W "/h1", &s) == 0 && s.st_nlink == 2); }
P(o_quota_statvfs) { char b[256]; RES(syscall(SYS_statfs, "/tmp", b) == 0); }
static uint32_t in_mask;
static void in_act(int k) {
    int f;
    switch (k) {
    case 0: f = open(W "/iv/f", O_WRONLY); (void)!write(f, "x", 1); close(f); break;
    case 1: chmod(W "/iv/f", 0600); break;
    case 2: f = open(W "/iv/f", O_RDONLY); close(f); break;
    case 3: f = open(W "/iv/f", O_RDONLY); { char c; (void)!read(f, &c, 1); } close(f); break;
    }
}
static int in_kind;
P(p_inotify_ev) {
    mkdir(W "/iv", 0755); int f = open(W "/iv/f", O_CREAT | O_WRONLY, 0644); (void)!write(f, "ab", 2); close(f);
    int in = inotify_init1(IN_NONBLOCK); inotify_add_watch(in, W "/iv", in_mask); in_act(in_kind);
    char b[1024]; ssize_t r = read(in, b, sizeof b);
    if (r > 0 && (((struct inotify_event *)b)->mask & in_mask)) PASS(name); else GAP(name, "no event (r=%d errno=%d)", (int)r, errno);
}

/* ---------- sockets ---------- */
static int s_dom, s_type, s_proto;
P(p_socket) { RES(socket(s_dom, s_type, s_proto) >= 0); }
P(n_lo_tcp4) {
    int l = socket(AF_INET, SOCK_STREAM, 0); struct sockaddr_in a = {.sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK)}; socklen_t n = sizeof a;
    if (l < 0 || bind(l, (void *)&a, sizeof a) || listen(l, 8) || getsockname(l, (void *)&a, &n)) { RES(0); return; }
    int c = socket(AF_INET, SOCK_STREAM, 0); RES(connect(c, (void *)&a, sizeof a) == 0 && accept(l, 0, 0) >= 0);
}
P(n_lo_tcp6) {
    int l = socket(AF_INET6, SOCK_STREAM, 0); struct sockaddr_in6 a = {.sin6_family = AF_INET6, .sin6_addr = IN6ADDR_LOOPBACK_INIT}; socklen_t n = sizeof a;
    if (l < 0 || bind(l, (void *)&a, sizeof a) || listen(l, 8) || getsockname(l, (void *)&a, &n)) { RES(0); return; }
    int c = socket(AF_INET6, SOCK_STREAM, 0); RES(connect(c, (void *)&a, sizeof a) == 0 && accept(l, 0, 0) >= 0);
}
P(n_abstract) { int s = socket(AF_UNIX, SOCK_STREAM, 0); struct sockaddr_un a = {.sun_family = AF_UNIX}; memcpy(a.sun_path, "\0lxsurf", 7); RES(bind(s, (void *)&a, offsetof(struct sockaddr_un, sun_path) + 7) == 0 && listen(s, 1) == 0); }
P(n_passcred) {
    int s[2], one = 1; if (socketpair(AF_UNIX, SOCK_STREAM, 0, s) || setsockopt(s[1], SOL_SOCKET, SO_PASSCRED, &one, sizeof one)) { RES(0); return; }
    (void)!write(s[0], "x", 1); char c, cb[128]; struct iovec v = {&c, 1}; struct msghdr m = {.msg_iov = &v, .msg_iovlen = 1, .msg_control = cb, .msg_controllen = sizeof cb};
    ssize_t r = recvmsg(s[1], &m, 0); struct cmsghdr *h = CMSG_FIRSTHDR(&m); if (r == 1 && h && h->cmsg_type == SCM_CREDENTIALS) PASS(name); else GAP(name, "no SCM_CREDENTIALS (r=%d)", (int)r);
}
P(n_peerpidfd) { int s[2], v; socklen_t l = sizeof v; if (socketpair(AF_UNIX, SOCK_STREAM, 0, s)) { RES(0); return; } RES(getsockopt(s[0], SOL_SOCKET, 77, &v, &l) == 0); }
static int opt_dom, opt_type, opt_lvl, opt_nr, opt_val;
P(p_sockopt) { int s = socket(opt_dom, opt_type, 0); if (s < 0) { RES(0); return; } RES(setsockopt(s, opt_lvl, opt_nr, &opt_val, sizeof opt_val) == 0); }
P(n_tcp_info) { int s = socket(AF_INET, SOCK_STREAM, 0); char b[256]; socklen_t l = sizeof b; RES(s >= 0 && getsockopt(s, IPPROTO_TCP, TCP_INFO, b, &l) == 0); }
P(n_multicast) { int s = socket(AF_INET, SOCK_DGRAM, 0); struct ip_mreq r = {.imr_multiaddr.s_addr = inet_addr("224.0.0.251"), .imr_interface.s_addr = htonl(INADDR_ANY)}; RES(s >= 0 && setsockopt(s, IPPROTO_IP, IP_ADD_MEMBERSHIP, &r, sizeof r) == 0); }
P(n_sendmmsg) { int s[2]; if (socketpair(AF_UNIX, SOCK_DGRAM, 0, s)) { RES(0); return; } struct iovec v = {"ab", 2}; struct mmsghdr m[2] = {{.msg_hdr = {.msg_iov = &v, .msg_iovlen = 1}}, {.msg_hdr = {.msg_iov = &v, .msg_iovlen = 1}}}; RES(sendmmsg(s[0], m, 2, 0) == 2); }
P(n_uevent) { int s = socket(AF_NETLINK, SOCK_DGRAM, 15); struct { unsigned short f, p; unsigned pid, g; } a = {AF_NETLINK, 0, 0, 1}; RES(s >= 0 && bind(s, (void *)&a, 12) == 0); }

/* ---------- process, security, debug ---------- */
static long pr_op, pr_a, pr_b;
P(p_prctl) { RES(prctl(pr_op, pr_a, pr_b, 0, 0) >= 0); }
P(s_landlock) { RES(syscall(444, 0, 0, 1) > 0); }
P(s_seccomp_notif) { unsigned a = 0x7fc00000; RES(syscall(317, 2, 0, &a) == 0); }
P(s_perf) { char a[128] = {0}; *(uint32_t *)a = 1; *(uint32_t *)(a + 4) = 112; RES(syscall(298, a, 0, -1, -1, 0) >= 0); }
P(s_bpf) { char a[120] = {0}; uint32_t *w = (void *)a; w[0] = 2; w[1] = 4; w[2] = 4; w[3] = 1; RES(syscall(321, 0, a, 120) >= 0); }
P(s_ptrace_syscall) {
    pid_t p = fork(); if (p == 0) { ptrace(PTRACE_TRACEME, 0, 0, 0); raise(SIGSTOP); getppid(); _exit(0); }
    int st; waitpid(p, &st, 0); ptrace(PTRACE_SETOPTIONS, p, 0, 1); if (ptrace(PTRACE_SYSCALL, p, 0, 0)) { RES(0); kill(p, 9); return; }
    waitpid(p, &st, 0); if (WIFSTOPPED(st) && WSTOPSIG(st) == (SIGTRAP | 0x80)) PASS(name); else GAP(name, "status=%x", st); kill(p, 9);
}
P(s_ptrace_seize) { pid_t p = fork(); if (p == 0) { pause(); _exit(0); } RES(ptrace(0x4206, p, 0, 0) == 0); kill(p, 9); }
P(s_vm_readv) { pid_t p = fork(); static int v = 5; if (p == 0) { pause(); _exit(0); } int o = 0; struct iovec l = {&o, 4}, r = {&v, 4}; RES(process_vm_readv(p, &l, 1, &r, 1, 0) == 4); kill(p, 9); }
P(s_core_flag) { struct rlimit r = {RLIM_INFINITY, RLIM_INFINITY}; setrlimit(RLIMIT_CORE, &r); (void)!chdir(W); pid_t p = fork(); if (p == 0) abort(); int st; waitpid(p, &st, 0); if (WCOREDUMP(st)) PASS(name); else GAP(name, "no core dump (status=%x)", st); }
P(s_timer_thread_cpu) { clockid_t c; struct timespec t; RES(clock_getcpuclockid(0, &c) == 0 && clock_gettime(c, &t) == 0); }
P(s_pidfd_poll) { pid_t p = fork(); if (p == 0) _exit(0); int f = syscall(434, p, 0); struct pollfd q = {f, POLLIN, 0}; RES(f >= 0 && poll(&q, 1, 2000) == 1); }
P(s_waitid_pidfd) { pid_t p = fork(); if (p == 0) _exit(7); int f = syscall(434, p, 0); siginfo_t i = {0}; RES(f >= 0 && waitid(3, f, &i, WEXITED) == 0 && i.si_status == 7); }
P(y_ptpeer) { int m = open("/dev/ptmx", O_RDWR | O_NOCTTY); int u = 0; ioctl(m, TIOCSPTLCK, &u); RES(m >= 0 && ioctl(m, 0x5441, O_RDWR | O_NOCTTY) >= 0); }
P(y_mq) { struct { long f, m, s, c, r[4]; } a = {0, 4, 64, 0, {0}}; RES(syscall(240, "lxq", O_CREAT | O_RDWR, 0600, &a) >= 0); }
P(y_keyctl) { RES(syscall(248, "user", "k", "v", 1, -2) >= 0); }

struct np { const char *n; probe_fn f; };
#define N(f) {#f, f}
static const struct np plain[] = {
    N(p_clone_fs), N(p_clone_files), N(p_clone_pidfd), N(p_clone3), N(p_mount_tmpfs), N(p_mount_bind), N(p_mount_proc), N(p_mount_overlay), N(p_mount_devpts),
    N(p_mount_cgroup2), N(p_mount_private), N(p_fsopen), N(p_open_tree), N(p_chroot),
    N(m_reserve_4g), N(m_reserve_64g), N(m_reserve_1t), N(m_reserve_16t), N(m_fixed_low), N(m_fixed_2g), N(m_fixed_8g), N(m_fixed_high), N(m_shared_file_64m), N(m_shared_file_coherent),
    N(m_hugetlb), N(m_thp), N(m_madv_free), N(m_mremap_dontunmap), N(m_userfaultfd), N(m_pkey), N(m_mseal), N(m_memfd_secret), N(m_growsdown),
    N(f_lock_pi), N(f_requeue), N(f_waitv), N(f_rseq), N(f_membarrier), N(f_io_uring), N(f_sched_fifo), N(f_sched_idle),
    N(t_nanosleep_1ms), N(t_nanosleep_100us), N(t_poll_1ms), N(t_timerfd_1ms), N(t_futex_1ms), N(t_epoll_1ms),
    N(o_tmpfile), N(o_direct), N(o_punch), N(o_seek_hole), N(o_copy_range), N(o_ficlone), N(o_exchange), N(o_ofd_lock), N(o_lease), N(o_xattr_user), N(o_name_to_handle),
    N(o_statx_btime), N(o_mknod_fifo), N(o_hardlink), N(o_quota_statvfs),
    N(n_lo_tcp4), N(n_lo_tcp6), N(n_abstract), N(n_passcred), N(n_peerpidfd), N(n_tcp_info), N(n_multicast), N(n_sendmmsg), N(n_uevent),
    N(s_landlock), N(s_seccomp_notif), N(s_perf), N(s_bpf), N(s_ptrace_syscall), N(s_ptrace_seize), N(s_vm_readv), N(s_core_flag), N(s_timer_thread_cpu), N(s_pidfd_poll), N(s_waitid_pidfd),
    N(y_ptpeer), N(y_mq), N(y_keyctl),
    N(l_cpus), N(l_groups), N(l_name_120), N(l_name_255), N(l_path_3000), N(l_inotify_longpath), N(l_inotify_longname), N(l_inotify_watches), N(l_ptimers), N(l_vmas), N(l_file_5g),
    N(l_unix_dgram_64k), N(l_unix_seq_64k), N(l_pipe_size), N(l_epoll), N(l_epoll_1000), N(l_unix_socks), N(l_udp_socks), N(l_tcp_socks), N(l_tcp_conns), N(l_rlimit_nofile), N(l_waitv_waiters), N(l_unix_names), N(l_pipes), N(l_fds), N(l_threads), N(l_procs),
};

struct ev { const char *n; long f; };
static const struct ev nss[] = { {"user", 0x10000000}, {"mnt", 0x20000}, {"pid", 0x20000000}, {"net", 0x40000000}, {"ipc", 0x8000000}, {"uts", 0x4000000}, {"cgroup", 0x2000000}, {"time", 0x80} };
static const struct { const char *n; int d, t, p; } socks[] = {
    {"inet6_tcp", AF_INET6, SOCK_STREAM, 0}, {"inet6_udp", AF_INET6, SOCK_DGRAM, 0}, {"icmp_ping", AF_INET, SOCK_DGRAM, 1}, {"raw_icmp", AF_INET, SOCK_RAW, 1}, {"packet", 17, SOCK_RAW, 0x300},
    {"netlink_route", 16, SOCK_RAW, 0}, {"netlink_uevent", 16, SOCK_RAW, 15}, {"netlink_generic", 16, SOCK_RAW, 16}, {"netlink_audit", 16, SOCK_RAW, 9}, {"netlink_netfilter", 16, SOCK_RAW, 12},
    {"vsock", 40, SOCK_STREAM, 0}, {"alg", 38, SOCK_SEQPACKET, 0}, {"bluetooth_hci", 31, SOCK_RAW, 1}, {"unix_seqpacket", 1, SOCK_SEQPACKET, 0}, {"mptcp", AF_INET, SOCK_STREAM, 262}, {"can", 29, SOCK_RAW, 1} };
static const struct { const char *n; int d, t, l, o, v; } opts[] = {
    {"so_reuseport", 2, 1, 1, 15, 1}, {"so_keepalive", 2, 1, 1, 9, 1}, {"so_linger_int", 2, 1, 1, 7, 65536}, {"so_priority", 2, 1, 1, 12, 1}, {"so_mark", 2, 1, 1, 36, 1}, {"so_timestampns", 2, 2, 1, 35, 1},
    {"so_zerocopy", 2, 1, 1, 60, 1}, {"so_busy_poll", 2, 2, 1, 46, 1}, {"tcp_nodelay", 2, 1, 6, 1, 1}, {"tcp_cork", 2, 1, 6, 3, 1}, {"tcp_keepidle", 2, 1, 6, 4, 60}, {"tcp_user_timeout", 2, 1, 6, 18, 5000},
    {"tcp_fastopen_connect", 2, 1, 6, 30, 1}, {"tcp_quickack", 2, 1, 6, 12, 1}, {"udp_gro", 2, 2, 17, 104, 1}, {"udp_segment", 2, 2, 17, 103, 1200}, {"ip_tos", 2, 2, 0, 1, 16}, {"ip_ttl", 2, 2, 0, 2, 64},
    {"ip_recverr", 2, 2, 0, 11, 1}, {"ip_mtu_discover", 2, 2, 0, 10, 2}, {"ip_pktinfo", 2, 2, 0, 8, 1}, {"ipv6_v6only", 10, 1, 41, 26, 1} };
static const struct { const char *n; long o, a, b; } prs[] = {
    {"set_pdeathsig", 1, 9, 0}, {"child_subreaper", 36, 1, 0}, {"no_new_privs", 38, 1, 0}, {"set_dumpable", 4, 0, 0}, {"set_timerslack", 29, 1000, 0}, {"set_thp_disable", 41, 1, 0}, {"cap_ambient_clear", 47, 4, 0},
    {"capbset_read", 23, 1, 0}, {"set_ptracer", 0x59616d61, -1, 0}, {"set_mdwe", 65, 1, 0}, {"get_spec_ctrl", 52, 0, 0}, {"set_syscall_dispatch_off", 59, 0, 0}, {"get_io_flusher", 58, 0, 0} };
static const struct { const char *n; uint32_t m; int k; } ins[] = {
    {"modify", IN_MODIFY, 0}, {"close_write", IN_CLOSE_WRITE, 0}, {"attrib", IN_ATTRIB, 1}, {"open", IN_OPEN, 2}, {"close_nowrite", IN_CLOSE_NOWRITE, 2}, {"access", IN_ACCESS, 3} };

static const char *const paths[] = {
    "/proc/self/maps", "/proc/self/smaps", "/proc/self/smaps_rollup", "/proc/self/status", "/proc/self/stat", "/proc/self/statm", "/proc/self/io", "/proc/self/limits", "/proc/self/environ", "/proc/self/cmdline",
    "/proc/self/auxv", "/proc/self/oom_score_adj", "/proc/self/oom_score", "/proc/self/cgroup", "/proc/self/mountinfo", "/proc/self/mounts", "/proc/self/fdinfo", "/proc/self/fdinfo/0", "/proc/self/fd", "/proc/self/ns",
    "/proc/self/ns/user", "/proc/self/ns/mnt", "/proc/self/ns/net", "/proc/self/ns/pid", "/proc/self/uid_map", "/proc/self/gid_map", "/proc/self/setgroups", "/proc/self/timerslack_ns", "/proc/self/task", "/proc/self/wchan",
    "/proc/self/stack", "/proc/self/syscall", "/proc/self/pagemap", "/proc/self/mem", "/proc/self/root", "/proc/self/cwd", "/proc/self/exe", "/proc/self/comm", "/proc/self/coredump_filter", "/proc/self/loginuid",
    "/proc/self/sched", "/proc/self/schedstat", "/proc/self/attr/current", "/proc/self/map_files", "/proc/self/clear_refs", "/proc/thread-self/comm",
    "/proc/cpuinfo", "/proc/meminfo", "/proc/stat", "/proc/uptime", "/proc/loadavg", "/proc/version", "/proc/filesystems", "/proc/devices", "/proc/partitions", "/proc/swaps", "/proc/vmstat", "/proc/zoneinfo",
    "/proc/interrupts", "/proc/softirqs", "/proc/buddyinfo", "/proc/slabinfo", "/proc/modules", "/proc/kallsyms", "/proc/cmdline", "/proc/mounts", "/proc/cgroups", "/proc/key-users", "/proc/keys", "/proc/diskstats",
    "/proc/bus/pci/devices", "/proc/bus/input/devices", "/proc/asound/cards", "/proc/iomem", "/proc/ioports", "/proc/kmsg", "/proc/locks", "/proc/crypto", "/proc/consoles", "/proc/tty/drivers", "/proc/acpi", "/proc/driver", "/proc/fb",
    "/proc/net/dev", "/proc/net/route", "/proc/net/tcp", "/proc/net/tcp6", "/proc/net/udp", "/proc/net/unix", "/proc/net/arp", "/proc/net/snmp", "/proc/net/if_inet6", "/proc/net/wireless", "/proc/net/netlink", "/proc/net/packet",
    "/proc/pressure/cpu", "/proc/sysvipc/shm",
    "/proc/sys/kernel/osrelease", "/proc/sys/kernel/pid_max", "/proc/sys/kernel/threads-max", "/proc/sys/kernel/random/uuid", "/proc/sys/kernel/random/boot_id", "/proc/sys/kernel/random/entropy_avail", "/proc/sys/kernel/hostname",
    "/proc/sys/kernel/shmmax", "/proc/sys/kernel/sem", "/proc/sys/kernel/yama/ptrace_scope", "/proc/sys/kernel/core_pattern", "/proc/sys/kernel/perf_event_paranoid", "/proc/sys/kernel/cap_last_cap", "/proc/sys/kernel/seccomp/actions_avail",
    "/proc/sys/kernel/overflowuid", "/proc/sys/kernel/ngroups_max", "/proc/sys/kernel/sched_rt_runtime_us", "/proc/sys/kernel/tainted",
    "/proc/sys/user/max_user_namespaces", "/proc/sys/fs/file-max", "/proc/sys/fs/nr_open", "/proc/sys/fs/file-nr", "/proc/sys/fs/inotify/max_user_watches", "/proc/sys/fs/inotify/max_user_instances", "/proc/sys/fs/pipe-max-size", "/proc/sys/fs/epoll/max_user_watches",
    "/proc/sys/vm/max_map_count", "/proc/sys/vm/overcommit_memory", "/proc/sys/vm/swappiness", "/proc/sys/vm/mmap_min_addr", "/proc/sys/vm/nr_hugepages", "/proc/sys/net/core/somaxconn", "/proc/sys/net/core/rmem_max", "/proc/sys/net/ipv4/ip_local_port_range",
    "/proc/sys/net/ipv4/ip_forward", "/proc/sys/net/ipv6/conf/all/disable_ipv6",
    "/sys/class/net", "/sys/class/net/lo/operstate", "/sys/class/drm", "/sys/class/input", "/sys/class/sound", "/sys/class/power_supply", "/sys/class/backlight", "/sys/class/block", "/sys/class/tty", "/sys/class/thermal", "/sys/class/hwmon",
    "/sys/class/hidraw", "/sys/class/video4linux", "/sys/class/bluetooth", "/sys/class/rfkill", "/sys/class/dmi/id/product_name", "/sys/class/dmi/id/sys_vendor", "/sys/class/leds", "/sys/class/usbmisc",
    "/sys/block", "/sys/bus/usb/devices", "/sys/bus/pci/devices", "/sys/bus/pci/drivers", "/sys/bus/hid/devices", "/sys/bus/i2c/devices", "/sys/dev/char", "/sys/dev/block", "/sys/devices", "/sys/devices/system/node/online",
    "/sys/devices/system/cpu/online", "/sys/devices/system/cpu/possible", "/sys/devices/system/cpu/cpu0/topology/core_id", "/sys/devices/system/cpu/cpu0/topology/thread_siblings_list", "/sys/devices/system/cpu/cpu0/cache/index0/size", "/sys/devices/system/cpu/cpu0/cache/index3/size",
    "/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq", "/sys/devices/system/cpu/vulnerabilities", "/sys/fs/cgroup", "/sys/fs/cgroup/cgroup.controllers", "/sys/fs/cgroup/cgroup.procs", "/sys/fs/bpf", "/sys/fs/fuse/connections",
    "/sys/kernel/mm/transparent_hugepage/enabled", "/sys/kernel/security", "/sys/kernel/debug", "/sys/kernel/tracing", "/sys/kernel/uevent_seqnum", "/sys/module", "/sys/firmware/efi", "/sys/firmware/acpi", "/sys/power/state",
    "/dev/null", "/dev/zero", "/dev/full", "/dev/random", "/dev/urandom", "/dev/tty", "/dev/console", "/dev/ptmx", "/dev/pts", "/dev/shm", "/dev/fd", "/dev/stdin", "/dev/kmsg", "/dev/mqueue", "/dev/hugepages", "/dev/fuse", "/dev/kvm", "/dev/net/tun",
    "/dev/loop-control", "/dev/loop0", "/dev/mapper/control", "/dev/snd", "/dev/snd/controlC0", "/dev/snd/timer", "/dev/snd/seq", "/dev/input", "/dev/input/event0", "/dev/uinput", "/dev/hidraw0", "/dev/dri", "/dev/dri/card0", "/dev/dri/renderD128",
    "/dev/video0", "/dev/vhost-net", "/dev/vsock", "/dev/ntsync", "/dev/udmabuf", "/dev/dma_heap", "/dev/rfkill", "/dev/bus/usb", "/dev/hpet", "/dev/rtc0", "/dev/cpu_dma_latency", "/dev/userfaultfd", "/dev/disk/by-uuid", "/dev/disk/by-id", "/dev/block", "/dev/char",
    "/dev/ttyS0", "/dev/tty0", "/dev/tty1", "/dev/nvme0n1", "/dev/sda", "/dev/watchdog", "/dev/autofs", "/dev/btrfs-control", "/dev/cuse", "/dev/i2c-0", "/dev/gpiochip0", "/dev/tpm0", "/dev/tpmrm0",
};
static const char *cur_path;
P(p_path) {
    if (access(cur_path, F_OK) != 0) { struct stat s; if (lstat(cur_path, &s) != 0) { GAP(name, "errno=%d", errno); return; } }
    PASS(name);
}

int main(int argc, char **argv)
{
    char nm[128];
    (void)argc; (void)argv;
    signal(SIGPIPE, SIG_IGN);
    mkdir(W, 0755);
    for (size_t i = 0; i < sizeof nss / sizeof *nss; i++) {
        ns_flag = nss[i].f; ns_name = nss[i].n;
        snprintf(nm, sizeof nm, "unshare_%s", nss[i].n); run_probe(nm, p_unshare);
        if (ns_flag != 0x80) { snprintf(nm, sizeof nm, "clone_new_%s", nss[i].n); run_probe(nm, p_ns_clone); }
    }
    for (size_t i = 0; i < sizeof socks / sizeof *socks; i++) { s_dom = socks[i].d; s_type = socks[i].t; s_proto = socks[i].p; snprintf(nm, sizeof nm, "sock_%s", socks[i].n); run_probe(nm, p_socket); }
    for (size_t i = 0; i < sizeof opts / sizeof *opts; i++) { opt_dom = opts[i].d; opt_type = opts[i].t; opt_lvl = opts[i].l; opt_nr = opts[i].o; opt_val = opts[i].v; snprintf(nm, sizeof nm, "opt_%s", opts[i].n); run_probe(nm, p_sockopt); }
    for (size_t i = 0; i < sizeof prs / sizeof *prs; i++) { pr_op = prs[i].o; pr_a = prs[i].a; pr_b = prs[i].b; snprintf(nm, sizeof nm, "prctl_%s", prs[i].n); run_probe(nm, p_prctl); }
    for (size_t i = 0; i < sizeof ins / sizeof *ins; i++) { in_mask = ins[i].m; in_kind = ins[i].k; snprintf(nm, sizeof nm, "inotify_%s", ins[i].n); run_probe(nm, p_inotify_ev); }
    for (size_t i = 0; i < sizeof paths / sizeof *paths; i++) { cur_path = paths[i]; snprintf(nm, sizeof nm, "path:%s", paths[i]); run_probe(nm, p_path); }
    for (long nr = 457; nr <= 471; nr++) {
        errno = 0; pid_t p = fork(); if (p == 0) { alarm(3); long r = syscall(nr, -1L, 0L, 0L, 0L, 0L, 0L); _exit(r == -1 && errno == ENOSYS ? 77 : 0); }
        int st = 0; waitpid(p, &st, 0); snprintf(nm, sizeof nm, "nr%ld", nr);
        if (WIFEXITED(st) && WEXITSTATUS(st) == 77) GAP(nm, "ENOSYS"); else PASS(nm);
    }
    for (size_t i = 0; i < sizeof plain / sizeof *plain; i++) run_probe(plain[i].n, plain[i].f);
    PASS("end");
    return 0;
}
