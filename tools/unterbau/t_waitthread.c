/* SPDX-License-Identifier: GPL-2.0-only
 * Children belong to the process, not to the thread that forked them: wait4 from another thread (node-pty),
 * getppid in a thread, SIGCHLD only for a dead process (never for a thread). */
#define TNAME "waitthread"
#include "t.h"
#include <pthread.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>

#define CHILD_DELAY_US 200000
#define SIGCHLD_WAIT_MS 5000

static volatile sig_atomic_t sigchld_seen;
static void on_sigchld(int sig) { (void)sig; sigchld_seen++; }

static pid_t spawn_exit(int code)
{
    pid_t p = fork();
    if (p == 0) {
        usleep(CHILD_DELAY_US);
        _exit(code);
    }
    return p;
}

struct waiting { pid_t pid; pid_t got; int status; int err; };

static void *wait_thr(void *arg)
{
    struct waiting *w = arg;
    errno = 0;
    w->got = waitpid(w->pid, &w->status, 0);
    w->err = errno;
    return 0;
}

static void *fork_thr(void *arg) { *(pid_t *)arg = spawn_exit(9); return 0; }
static void *ppid_thr(void *arg) { *(pid_t *)arg = getppid(); return 0; }
static void *noop_thr(void *arg) { return arg; }
static void *sleep_thr(void *arg) { (void)arg; for (;;) pause(); return 0; }
static void *exit_group_thr(void *arg) { (void)arg; usleep(CHILD_DELAY_US); syscall(SYS_exit_group, 3); return 0; }

static void run_thread(void *(*fn)(void *), void *arg)
{
    pthread_t t;
    if (pthread_create(&t, 0, fn, arg) == 0)
        pthread_join(t, 0);
}

static void wait_from_other_thread(void)
{
    struct waiting w = { .pid = spawn_exit(7) };
    run_thread(wait_thr, &w);
    CHECK("wait_from_other_thread", w.got == w.pid && WIFEXITED(w.status) && WEXITSTATUS(w.status) == 7,
          "got %d want %d errno %d status 0x%x", (int)w.got, (int)w.pid, w.err, w.status);
    if (w.got != w.pid)
        waitpid(w.pid, 0, 0);
}

static void wait_for_child_of_dead_thread(void)
{
    pid_t child = -1;
    int status = 0;
    run_thread(fork_thr, &child);
    pid_t got = waitpid(child, &status, 0);
    CHECK("child_outlives_forking_thread", got == child && WEXITSTATUS(status) == 9, "got %d want %d errno %d status 0x%x", (int)got, (int)child, errno, status);
}

static void getppid_in_thread(void)
{
    pid_t seen = -1;
    run_thread(ppid_thr, &seen);
    CHECK("getppid_in_thread", seen == getppid(), "thread sees %d, main sees %d", (int)seen, (int)getppid());
}

static void no_sigchld_for_threads(void)
{
    sigchld_seen = 0;
    for (int i = 0; i < 4; i++)
        run_thread(noop_thr, 0);
    usleep(CHILD_DELAY_US);
    CHECK("no_sigchld_for_threads", sigchld_seen == 0, "%d SIGCHLD after 4 thread exits", (int)sigchld_seen);
}

static void threads_are_not_children(void)
{
    pthread_t t;
    pthread_create(&t, 0, sleep_thr, 0);
    errno = 0;
    pid_t got = waitpid(-1, 0, WNOHANG);
    CHECK("threads_are_not_children", got == -1 && errno == ECHILD, "waitpid %d errno %d", (int)got, errno);
}

/* The libuv pattern: SIGCHLD, then ONE non-blocking waitpid. The signal must not come before the child is waitable. */
static void sigchld_after_group_exit(void)
{
    sigset_t block, old;
    sigemptyset(&block);
    sigaddset(&block, SIGCHLD);
    sigprocmask(SIG_BLOCK, &block, &old);
    sigchld_seen = 0;
    pid_t child = fork();
    if (child == 0) {
        pthread_t t[4];
        for (int i = 0; i < 3; i++)
            pthread_create(&t[i], 0, sleep_thr, 0);
        pthread_create(&t[3], 0, exit_group_thr, 0);
        for (;;)
            pause();
    }
    struct timespec limit = { .tv_sec = SIGCHLD_WAIT_MS / 1000 };
    int sig = sigtimedwait(&block, 0, &limit);
    int status = 0;
    pid_t got = waitpid(child, &status, WNOHANG);
    CHECK("sigchld_after_group_exit", sig == SIGCHLD && got == child && WEXITSTATUS(status) == 3,
          "sig %d waitpid %d want %d status 0x%x", sig, (int)got, (int)child, status);
    if (got != child) {
        kill(child, SIGKILL);
        waitpid(child, 0, 0);
    }
    sigprocmask(SIG_SETMASK, &old, 0);
}

int main(void)
{
    struct sigaction sa = { .sa_handler = on_sigchld, .sa_flags = SA_RESTART };
    sigaction(SIGCHLD, &sa, 0);
    wait_from_other_thread();
    wait_for_child_of_dead_thread();
    getppid_in_thread();
    no_sigchld_for_threads();
    sigchld_after_group_exit();
    threads_are_not_children();
    return 0;
}
