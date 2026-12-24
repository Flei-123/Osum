/* SPDX-License-Identifier: GPL-2.0-only
 * SIGCHLD must not arrive before the child can be reaped: a parent that reaps only from the handler with
 * WNOHANG (Python's forkserver) gets 0 back, the signal is used up, and it waits forever. Needs several
 * CPUs: threads still running elsewhere keep the child unreapable. Runs unchanged on a Linux host. */
#define TNAME "sigreap"
#include "t.h"
#include <pthread.h>
#include <signal.h>
#include <sys/wait.h>

#define ROUNDS 40
#define BUSY_THREADS 3
#define LOST_AFTER_SECONDS 3
#define EXIT_STATUS 7

static volatile sig_atomic_t reaped, patience_over, seen_code, seen_status, wait_status_seen;

static void on_child(int sig, siginfo_t *info, void *context)
{
    (void)sig;
    (void)context;
    int saved = errno, status;
    seen_code = info->si_code;
    seen_status = info->si_status;
    while (waitpid(-1, &status, WNOHANG) > 0) {
        wait_status_seen = status;
        reaped++;
    }
    errno = saved;
}

static void on_alarm(int sig)
{
    (void)sig;
    patience_over = 1;
}

static void *spin(void *arg)
{
    for (volatile unsigned long turns = 0;; turns++)
        ;
    return arg;
}

static void keep_cpus_busy(void)
{
    pthread_t thread;
    for (int i = 0; i < BUSY_THREADS; i++)
        pthread_create(&thread, 0, spin, 0);
}

static void child_exits(void)
{
    _exit(EXIT_STATUS);
}

static void child_exits_with_threads(void)
{
    keep_cpus_busy();
    _exit(EXIT_STATUS);
}

static void child_killed_with_threads(void)
{
    keep_cpus_busy();
    kill(getpid(), SIGKILL);
}

/* Returns 0 when the child was reaped from the handler, -1 when the news got lost. */
static int one_round(void (*child)(void))
{
    sigset_t open;
    sigemptyset(&open);
    reaped = patience_over = seen_code = seen_status = wait_status_seen = 0;
    pid_t pid = fork();
    if (pid == 0) {
        child();
        _exit(99);
    }
    alarm(LOST_AFTER_SECONDS);
    while (!reaped && !patience_over)
        sigsuspend(&open);
    alarm(0);
    if (reaped)
        return 0;
    waitpid(pid, 0, 0);
    return -1;
}

static void rounds(const char *name, void (*child)(void), int code, int status, int wait_status)
{
    for (int round = 0; round < ROUNDS; round++) {
        if (one_round(child) != 0) {
            FAIL(name, "SIGCHLD lost in round %d", round);
            return;
        }
        if (seen_code != code || seen_status != status || wait_status_seen != wait_status) {
            FAIL(name, "round %d: si_code=%d si_status=%d status=%d", round, (int)seen_code, (int)seen_status,
                 (int)wait_status_seen);
            return;
        }
    }
    PASS(name);
}

int main(void)
{
    struct sigaction child_action = { 0 }, alarm_action = { 0 };
    child_action.sa_sigaction = on_child;
    child_action.sa_flags = SA_SIGINFO;
    alarm_action.sa_handler = on_alarm;
    sigaction(SIGCHLD, &child_action, 0);
    sigaction(SIGALRM, &alarm_action, 0);
    sigset_t blocked;
    sigemptyset(&blocked);
    sigaddset(&blocked, SIGCHLD);
    sigaddset(&blocked, SIGALRM);
    sigprocmask(SIG_BLOCK, &blocked, 0);

    rounds("exit", child_exits, CLD_EXITED, EXIT_STATUS, EXIT_STATUS << 8);
    rounds("exit_group_of_threads", child_exits_with_threads, CLD_EXITED, EXIT_STATUS, EXIT_STATUS << 8);
    rounds("threads_killed", child_killed_with_threads, CLD_KILLED, SIGKILL, SIGKILL);
    return 0;
}
