/* SPDX-License-Identifier: GPL-2.0-only
 * tools/unterbau/t_forkintact.c -- nothing a child does may change the memory of the process that forked it.
 *
 * A long-lived single-threaded server forks many multi-threaded children. In each child one thread writes a
 * copy-on-write page (the kernel breaks the share) while a second one releases the same page, by mapping fresh
 * memory over it or by unmapping it (two different kernel paths). Both sides drop a reference on the shared frame; dropping two for one mapping frees a frame
 * the server still maps. The server then dirties new memory, so a wrongly freed frame gets reused and shows up.
 */
#define TNAME "forkintact"
#include "t.h"
#include <pthread.h>
#include <sched.h>
#include <setjmp.h>
#include <signal.h>
#include <stdint.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <time.h>

#define PG 4096
#define PAGES 128
#define CHURN_PAGES (PAGES * 4)
#define RUN_SECONDS 10
#define WORD 16

static unsigned char *heir;
static uint64_t turn;
static __thread sigjmp_buf skip;

typedef void (*release_fn)(void *page);

static void replace_page(void *page)
{
    mmap(page, PG, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0);
}

static void unmap_page(void *page)
{
    munmap(page, PG);
}

static uint64_t pattern(int page)
{
    return 0x5E5E000000000000ull + (uint64_t)page;
}

static uint64_t *slot(int page)
{
    return (uint64_t *)(heir + (size_t)page * PG) + WORD;
}

/* The writer may find the page gone; that only ends this one store. */
static void on_fault(int sig)
{
    (void)sig;
    siglongjmp(skip, 1);
}

static void wait_turn(uint64_t want)
{
    while (__atomic_load_n(&turn, __ATOMIC_ACQUIRE) < want)
        sched_yield();
}

static void *writer_main(void *arg)
{
    (void)arg;
    for (int p = 0; p < PAGES; p++) {
        wait_turn((uint64_t)p + 1);
        if (!sigsetjmp(skip, 1))
            *(volatile uint64_t *)slot(p) = 1;
    }
    return NULL;
}

static void child_main(release_fn release)
{
    signal(SIGSEGV, on_fault);
    pthread_t writer;
    pthread_create(&writer, NULL, writer_main, NULL);
    for (int p = 0; p < PAGES; p++) {
        __atomic_store_n(&turn, (uint64_t)p + 1, __ATOMIC_RELEASE);
        release(heir + (size_t)p * PG);
    }
    pthread_join(writer, NULL);
    _exit(0);
}

static int damaged_pages(void)
{
    int bad = 0;
    for (int p = 0; p < PAGES; p++)
        if (*(volatile uint64_t *)slot(p) != pattern(p))
            bad++;
    return bad;
}

/* Fills fresh frames with junk, so that a frame freed too early is visibly reused. */
static int damaged_after_churn(void)
{
    size_t len = (size_t)CHURN_PAGES * PG;
    unsigned char *churn = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (churn == MAP_FAILED)
        return -1;
    memset(churn, 0xA5, len);
    int bad = damaged_pages();
    munmap(churn, len);
    return bad;
}

/* A child forked afterwards must inherit intact memory. */
static int heir_child_sees_damage(void)
{
    pid_t child = fork();
    if (child == 0)
        _exit(damaged_pages() != 0);
    int status = 0;
    if (child < 0 || waitpid(child, &status, 0) != child)
        return 1;
    return !WIFEXITED(status) || WEXITSTATUS(status) != 0;
}

static long now_s(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec;
}

static void run_case(const char *intact_name, const char *next_name, release_fn release)
{
    heir = mmap(NULL, (size_t)PAGES * PG, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (heir == MAP_FAILED) {
        FAIL(intact_name, "setup errno=%d", errno);
        return;
    }
    for (int p = 0; p < PAGES; p++)
        *slot(p) = pattern(p);
    turn = 0;
    int bad = 0, late = 0, rounds = 0;
    for (long end = now_s() + RUN_SECONDS; !bad && !late && now_s() < end; rounds++) {
        __atomic_store_n(&turn, 0, __ATOMIC_RELEASE);
        pid_t child = fork();
        if (child == 0)
            child_main(release);
        if (child < 0 || waitpid(child, NULL, 0) != child)
            break;
        bad = damaged_after_churn();
        late = heir_child_sees_damage();
    }
    CHECK(intact_name, rounds > 0 && bad == 0, "damaged_pages=%d rounds=%d", bad, rounds);
    CHECK(next_name, rounds > 0 && !late, "rounds=%d", rounds);
}

int main(void)
{
    run_case("map_fixed_server_intact", "map_fixed_next_child_intact", replace_page);
    run_case("munmap_server_intact", "munmap_next_child_intact", unmap_page);
    return 0;
}
