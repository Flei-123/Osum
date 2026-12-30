/* SPDX-License-Identifier: GPL-2.0-only
 * The clock of a PipeWire graph, primitive by primitive: an absolute timerfd drives a cycle, eventfds that
 * travelled over a unix socket wake the client process, the activation state lives in a shared memfd. */
#define TNAME "graphclock"
#include "t.h"
#include <linux/futex.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/timerfd.h>
#include <sys/wait.h>
#include <time.h>

#define CYCLES 100
#define PERIOD_NS 5000000LL
#define WAIT_MS 2000

struct shared {
    volatile int cycle;
    volatile int done;
};

static long long now_ns(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000000000LL + ts.tv_nsec;
}

static void arm(int tfd, long long at)
{
    struct itimerspec its = {0};
    its.it_value.tv_sec = at / 1000000000LL;
    its.it_value.tv_nsec = at % 1000000000LL;
    timerfd_settime(tfd, TFD_TIMER_ABSTIME, &its, NULL);
}

static int watch(int ep, int fd)
{
    struct epoll_event ev = {.events = EPOLLIN, .data.fd = fd};
    return epoll_ctl(ep, EPOLL_CTL_ADD, fd, &ev);
}

/* Returns the ready descriptor after draining its counter, -1 on a timeout. */
static int next_ready(int ep)
{
    struct epoll_event ev;
    uint64_t n;
    if (epoll_wait(ep, &ev, 1, WAIT_MS) != 1 || read(ev.data.fd, &n, 8) != 8)
        return -1;
    return ev.data.fd;
}

static void signal_fd(int fd)
{
    uint64_t one = 1;
    (void)!write(fd, &one, 8);
}

static void send_fds(int sock, int *fds, int count)
{
    char byte = 0, ctl[CMSG_SPACE(3 * sizeof(int))] = {0};
    struct iovec io = {&byte, 1};
    struct msghdr m = {.msg_iov = &io, .msg_iovlen = 1, .msg_control = ctl, .msg_controllen = CMSG_SPACE(count * sizeof(int))};
    struct cmsghdr *c = CMSG_FIRSTHDR(&m);
    c->cmsg_level = SOL_SOCKET;
    c->cmsg_type = SCM_RIGHTS;
    c->cmsg_len = CMSG_LEN(count * sizeof(int));
    memcpy(CMSG_DATA(c), fds, count * sizeof(int));
    sendmsg(sock, &m, 0);
}

static int recv_fds(int sock, int *fds, int count)
{
    char byte, ctl[CMSG_SPACE(3 * sizeof(int))] = {0};
    struct iovec io = {&byte, 1};
    struct msghdr m = {.msg_iov = &io, .msg_iovlen = 1, .msg_control = ctl, .msg_controllen = sizeof ctl};
    if (recvmsg(sock, &m, 0) != 1 || !CMSG_FIRSTHDR(&m))
        return -1;
    memcpy(fds, CMSG_DATA(CMSG_FIRSTHDR(&m)), count * sizeof(int));
    return 0;
}

/* The client node: woken through the received eventfd, answers through the other one. */
static int client(int sock)
{
    int fds[3];
    if (recv_fds(sock, fds, 3))
        return 1;
    struct shared *s = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, fds[2], 0);
    int ep = epoll_create1(EPOLL_CLOEXEC);
    watch(ep, fds[0]);
    for (int i = 1; i <= CYCLES; i++) {
        if (next_ready(ep) != fds[0] || s->cycle != i)
            return 2;
        s->done = i;
        signal_fd(fds[1]);
    }
    syscall(SYS_futex, &s->done, FUTEX_WAKE, 1, NULL, NULL, 0);
    return 0;
}

static int timer_cycles(void)
{
    int tfd = timerfd_create(CLOCK_MONOTONIC, TFD_CLOEXEC | TFD_NONBLOCK);
    int ep = epoll_create1(EPOLL_CLOEXEC);
    watch(ep, tfd);
    long long at = now_ns();
    int ran = 0;
    while (ran < CYCLES) {
        at += PERIOD_NS;
        arm(tfd, at);
        if (next_ready(ep) != tfd)
            break;
        ran++;
    }
    return ran;
}

static int graph_cycles(struct shared *s, int ep, int tfd, int go, int back)
{
    long long at = now_ns();
    for (int i = 1; i <= CYCLES; i++) {
        at += PERIOD_NS;
        arm(tfd, at);
        if (next_ready(ep) != tfd)
            return i - 1;
        s->cycle = i;
        signal_fd(go);
        if (next_ready(ep) != back || s->done != i)
            return i - 1;
    }
    return CYCLES;
}

int main(void)
{
    long long t0 = now_ns();
    int ran = timer_cycles();
    long long ms = (now_ns() - t0) / 1000000;
    CHECK("absolute_timer_rearm", ran == CYCLES, "cycles=%d", ran);
    CHECK("absolute_timer_pace", ms >= 450 && ms < 2000, "ms=%lld", ms);

    int sock[2];
    socketpair(AF_UNIX, SOCK_STREAM, 0, sock);
    int child = fork();
    if (child == 0)
        _exit(client(sock[1]));
    int fds[3] = {eventfd(0, EFD_NONBLOCK), eventfd(0, EFD_NONBLOCK), memfd_create("activation", MFD_CLOEXEC)};
    (void)!ftruncate(fds[2], 4096);
    struct shared *s = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, fds[2], 0);
    send_fds(sock[0], fds, 3);

    int tfd = timerfd_create(CLOCK_MONOTONIC, TFD_CLOEXEC | TFD_NONBLOCK);
    int ep = epoll_create1(EPOLL_CLOEXEC);
    watch(ep, tfd);
    watch(ep, fds[1]);
    int graph = graph_cycles(s, ep, tfd, fds[0], fds[1]);
    CHECK("passed_eventfd_cycles", graph == CYCLES, "cycles=%d done=%d", graph, s->done);
    int st = 0;
    waitpid(child, &st, 0);
    CHECK("client_saw_every_cycle", st == 0, "status=%d", st);
    return 0;
}
