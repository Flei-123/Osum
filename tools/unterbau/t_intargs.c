/* SPDX-License-Identifier: GPL-2.0-only
 * -1 and negative pid_t/uid_t arguments with zero in the upper half of the register, which is how glibc passes
 * them (kernel/lib/intarg.fi). Raw syscalls, so the musl build sends exactly those bits. Runs unchanged on Linux
 * as root. */
#define TNAME "intargs"
#include "t.h"
#include <signal.h>
#include <sys/syscall.h>
#include <sys/wait.h>

#define ZERO_EXTENDED(v) ((unsigned long)(unsigned int)(v))
#define CHILD_CODE 7

static pid_t child_that_exits(void)
{
    pid_t p = fork();
    if (p == 0)
        _exit(CHILD_CODE);
    return p;
}

static pid_t child_that_pauses(void)
{
    pid_t p = fork();
    if (p == 0) {
        setpgid(0, 0);
        for (;;)
            pause();
    }
    setpgid(p, p);
    return p;
}

static void wait_for_any_child(void)
{
    int st = 0;
    pid_t p = child_that_exits();
    long got = syscall(SYS_wait4, ZERO_EXTENDED(-1), &st, 0, 0);
    CHECK("wait_any", got == p && WEXITSTATUS(st) == CHILD_CODE, "got=%ld errno=%d", got, errno);
    waitpid(p, &st, 0);
}

static void poll_for_any_child_and_signal_its_group(void)
{
    int st = 0;
    pid_t p = child_that_pauses();
    long got = syscall(SYS_wait4, ZERO_EXTENDED(-1), &st, WNOHANG, 0);
    CHECK("wait_any_nohang_alive", got == 0, "got=%ld errno=%d", got, errno);
    long sent = syscall(SYS_kill, ZERO_EXTENDED(-p), SIGKILL);
    CHECK("kill_group", sent == 0, "rc=%ld errno=%d", sent, errno);
    if (sent != 0)
        kill(p, SIGKILL);
    waitpid(p, &st, 0);
}

/* In a child: a kernel that takes 0xffffffff for a user id takes the rights of the whole test away. */
static void keep_ids(const char *name, long number, int args)
{
    int st = -1;
    pid_t p = fork();
    if (p == 0) {
        unsigned long keep = ZERO_EXTENDED(-1);
        long rc = args == 3 ? syscall(number, keep, keep, keep) : syscall(number, keep, keep);
        _exit(!(rc == 0 && getuid() == 0 && geteuid() == 0 && getgid() == 0));
    }
    waitpid(p, &st, 0);
    CHECK(name, st == 0, "status=%d", st);
}

int main(void)
{
    wait_for_any_child();
    poll_for_any_child_and_signal_its_group();
    keep_ids("setresuid_unchanged", SYS_setresuid, 3);
    keep_ids("setreuid_unchanged", SYS_setreuid, 2);
    keep_ids("setresgid_unchanged", SYS_setresgid, 3);
    return 0;
}
