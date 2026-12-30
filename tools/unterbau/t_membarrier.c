/* SPDX-License-Identifier: GPL-2.0-only
 * membarrier(2) the way V8, SpiderMonkey and Widevine use it: query, register, then ask for the barrier. */
#define TNAME "membarrier"
#include "t.h"
#include <pthread.h>
#include <sys/syscall.h>
#include <sys/wait.h>

#define QUERY 0
#define PRIVATE 8
#define REGISTER_PRIVATE 16
#define SYNC_CORE 32
#define REGISTER_SYNC_CORE 64
#define REGISTRATIONS 512

static long mb(int cmd)
{
    return syscall(SYS_membarrier, cmd, 0, 0);
}

static volatile int stop;

static void *spin(void *arg)
{
    while (!stop)
        ;
    return arg;
}

static void *register_from_thread(void *arg)
{
    mb(REGISTER_SYNC_CORE);
    return arg;
}

int main(void)
{
    long mask = mb(QUERY);
    CHECK("query", mask > 0 && (mask & (REGISTER_PRIVATE | SYNC_CORE)) == (REGISTER_PRIVATE | SYNC_CORE), "mask=%ld", mask);
    long r = mb(PRIVATE);
    CHECK("unregistered_eperm", r < 0 && errno == EPERM, "r=%ld errno=%d", r, errno);
    CHECK("register_private", mb(REGISTER_PRIVATE) == 0, "errno=%d", errno);

    pthread_t busy, other;
    pthread_create(&busy, NULL, spin, NULL);
    CHECK("private_with_running_thread", mb(PRIVATE) == 0, "errno=%d", errno);
    pthread_create(&other, NULL, register_from_thread, NULL);
    pthread_join(other, NULL);
    CHECK("registration_is_per_process", mb(SYNC_CORE) == 0, "errno=%d", errno);
    stop = 1;
    pthread_join(busy, NULL);

    long reg = mb(REGISTRATIONS);
    CHECK("registrations", reg == (REGISTER_PRIVATE | REGISTER_SYNC_CORE), "reg=%ld", reg);

    int child = fork();
    if (child == 0)
        _exit(mb(PRIVATE) == 0 ? 0 : 1);
    int st = 0;
    waitpid(child, &st, 0);
    CHECK("fork_keeps_registration", st == 0, "status=%d", st);

    r = mb(1 << 20);
    CHECK("unknown_einval", r < 0 && errno == EINVAL, "r=%ld errno=%d", r, errno);
    return 0;
}
