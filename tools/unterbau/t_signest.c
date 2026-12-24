/* A second signal while a handler runs: every frame must return, also when the inner handler leaves with
 * siglongjmp, and sigaltstack must keep telling where it runs. Python's multiprocessing forkserver dies without
 * this (SIGCHLD while SIGTERM is handled). Runs unchanged on a Linux host. */
#define TNAME "signest"
#include "t.h"
#include <setjmp.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/wait.h>

#define ALT_BYTES 65536

static volatile sig_atomic_t outer_done, inner_done, third_done, on_stack_after;
static sigjmp_buf back;

static void third(int s)
{
    (void)s;
    third_done++;
}

static void inner(int s)
{
    (void)s;
    raise(SIGWINCH);
    inner_done++;
}

static void outer(int s)
{
    (void)s;
    raise(SIGUSR2);
    stack_t now;
    sigaltstack(0, &now);
    on_stack_after = (now.ss_flags & SS_ONSTACK) != 0;
    outer_done++;
}

static void leave(int s)
{
    (void)s;
    siglongjmp(back, 1);
}

static void outer_catching_longjmp(int s)
{
    (void)s;
    if (!sigsetjmp(back, 1))
        raise(SIGUSR2);
    outer_done++;
}

static int handle(int sig, void (*fn)(int), int flags)
{
    struct sigaction a = { 0 };
    a.sa_handler = fn;
    a.sa_flags = flags;
    return sigaction(sig, &a, 0);
}

/* Each shape runs in its own process: a kernel that cannot return from a frame crashes or spins there. */
static void shape(const char *name, int (*fn)(void))
{
    int st = -1;
    pid_t p = fork();
    if (p == 0) {
        alarm(5);
        _exit(fn());
    }
    waitpid(p, &st, 0);
    CHECK(name, st == 0, "status=%d", st);
}

static int nested(void)
{
    handle(SIGUSR1, outer, 0);
    handle(SIGUSR2, inner, 0);
    handle(SIGWINCH, third, 0);
    for (int i = 0; i < 100; i++)
        raise(SIGUSR1);
    return !(outer_done == 100 && inner_done == 100 && third_done == 100);
}

static int left_by_longjmp(void)
{
    handle(SIGUSR1, outer_catching_longjmp, 0);
    handle(SIGUSR2, leave, 0);
    for (int i = 0; i < 100; i++)
        raise(SIGUSR1);
    return outer_done != 100;
}

static int alternate_stack(void)
{
    stack_t alt = { .ss_sp = malloc(ALT_BYTES), .ss_size = ALT_BYTES };
    if (!alt.ss_sp || sigaltstack(&alt, 0) != 0)
        return 2;
    handle(SIGUSR1, outer, SA_ONSTACK);
    handle(SIGUSR2, inner, SA_ONSTACK);
    handle(SIGWINCH, third, SA_ONSTACK);
    raise(SIGUSR1);
    stack_t now;
    sigaltstack(0, &now);
    return !(outer_done == 1 && on_stack_after && !(now.ss_flags & SS_ONSTACK));
}

int main(void)
{
    shape("nested", nested);
    shape("longjmp_out_of_inner", left_by_longjmp);
    shape("altstack", alternate_stack);
    return 0;
}
