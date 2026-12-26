/* SPDX-License-Identifier: GPL-2.0-only
 * tools/unterbau/t_handoff.c -- the scheduler's wake hand-off must not starve a task.
 * A periodic waker hands the CPU to a reader on every round. A task whose slot lies
 * between those two still has to run (one CPU, so everything shares one run queue).
 */
#define TNAME "handoff"
#include "t.h"
#include <pthread.h>
#include <time.h>

#define SPINNERS 2
#define WINDOW_NS 1000000000L
#define SETTLE_NS 200000000L
#define PERIOD_NS 1000000L

static int ping[2];
static volatile int stop;
static volatile unsigned long victim_loops;

static void nap(long ns)
{
    struct timespec ts = { ns / 1000000000L, ns % 1000000000L };
    nanosleep(&ts, 0);
}

static void *waker(void *arg)
{
    while (!stop) {
        (void)!write(ping[1], "x", 1);
        nap(PERIOD_NS);
    }
    (void)!write(ping[1], "x", 1);
    return arg;
}

static void *victim(void *arg)
{
    while (!stop)
        victim_loops++;
    return arg;
}

static void *reader(void *arg)
{
    char c;
    while (!stop && read(ping[0], &c, 1) == 1)
        ;
    return arg;
}

static void *spinner(void *arg)
{
    while (!stop)
        __builtin_ia32_pause();
    return arg;
}

int main(void)
{
    /* creation order is slot order: the victim sits between the waker and the reader */
    void *(*const bodies[])(void *) = { waker, victim, reader, spinner, spinner };
    pthread_t t[3 + SPINNERS];
    CHECK("pipe", pipe(ping) == 0, "errno=%d", errno);
    for (int i = 0; i < 3 + SPINNERS; i++)
        CHECK("thread", pthread_create(&t[i], 0, bodies[i], 0) == 0, "task %d", i);
    nap(SETTLE_NS);
    unsigned long before = victim_loops;
    nap(WINDOW_NS);
    unsigned long done = victim_loops - before;
    CHECK("no_starvation", done > 0, "no progress in %ld ms", WINDOW_NS / 1000000L);
    stop = 1;
    for (int i = 0; i < 3 + SPINNERS; i++)
        pthread_join(t[i], 0);
    return 0;
}
