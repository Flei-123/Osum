/* SPDX-License-Identifier: GPL-2.0-only
 * tools/unterbau/t_cowflush.c -- a copy-on-write break must never leave a sibling CPU on the old frame.
 *
 * Three parties work on one copy-on-write page per step:
 *   reader   loads the page first (its CPU now caches the old translation), then re-reads once the writer is done
 *   breaker  writes the page, which makes the kernel replace the frame behind it
 *   writer   writes the page a moment later and then publishes that it did
 * The writer is either a sibling thread (the reader must see its value) or a forked child (the reader must not).
 */
#define TNAME "cowflush"
#include "t.h"
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <time.h>

#define PG 4096
#define PAGES 256
#define BREAKER_WORD 0
#define WRITER_WORD 64
#define ORIGINAL 0x1111111111111111ull
#define CHILD_MARK 0xCCCCCCCCCCCCCCCCull
#define RUN_SECONDS 20
#define MAX_DELAY_PAUSES 400
#define SPINS_BEFORE_YIELD 20000
#define FILE_PATH "/tmp/cowflush.bin"

enum writer_kind { THREAD_WRITER, CHILD_WRITER };

/* Lives in a MAP_SHARED page so a forked writer sees the same hand-over counters. */
struct board {
    volatile uint64_t warm_request;
    volatile uint64_t warm_done;
    volatile uint64_t go;
    volatile uint64_t written;
    volatile uint64_t checked;
    volatile uint64_t stale;
    volatile uint64_t quit;
    volatile uint64_t *volatile page;
};

static struct board *board;

static void pause_cpu(void) { __asm__ volatile("pause"); }

/* Returns 0 when the run is being torn down. */
static int wait_for(volatile uint64_t *counter, uint64_t seq)
{
    for (long spin = 0; __atomic_load_n(counter, __ATOMIC_ACQUIRE) < seq; spin++) {
        if (__atomic_load_n(&board->quit, __ATOMIC_ACQUIRE))
            return 0;
        if (spin > SPINS_BEFORE_YIELD)
            sched_yield();
        else
            pause_cpu();
    }
    return 1;
}

static void post(volatile uint64_t *counter, uint64_t seq) { __atomic_store_n(counter, seq, __ATOMIC_RELEASE); }

static void write_steps(enum writer_kind kind, uint64_t first, uint64_t last)
{
    unsigned rnd = (unsigned)first * 2654435761u + 1;
    for (uint64_t seq = first; seq <= last && wait_for(&board->go, seq); seq++) {
        rnd = rnd * 1103515245u + 12345u;
        for (unsigned d = (rnd >> 16) % MAX_DELAY_PAUSES; d; d--)
            pause_cpu();
        board->page[WRITER_WORD] = kind == CHILD_WRITER ? CHILD_MARK : seq;
        post(&board->written, seq);
    }
}

static void *reader_main(void *arg)
{
    enum writer_kind kind = *(enum writer_kind *)arg;
    for (uint64_t seq = 1; wait_for(&board->warm_request, seq); seq++) {
        volatile uint64_t *page = board->page;
        (void)page[WRITER_WORD];
        post(&board->warm_done, seq);
        if (!wait_for(&board->written, seq))
            break;
        uint64_t got = page[WRITER_WORD];
        if (got != (kind == CHILD_WRITER ? ORIGINAL : seq))
            __atomic_add_fetch(&board->stale, 1, __ATOMIC_RELAXED);
        post(&board->checked, seq);
    }
    return NULL;
}

static void *writer_main(void *arg)
{
    (void)arg;
    write_steps(THREAD_WRITER, 1, UINT64_MAX);
    return NULL;
}

/* One step per page; `seq` numbers the steps across rounds. */
static void break_pages(unsigned char *base, uint64_t seq)
{
    for (int p = 0; p < PAGES; p++, seq++) {
        board->page = (volatile uint64_t *)(base + (size_t)p * PG);
        post(&board->warm_request, seq);
        wait_for(&board->warm_done, seq);
        post(&board->go, seq);
        board->page[BREAKER_WORD] = seq;
        wait_for(&board->checked, seq);
    }
}

static unsigned char *fill_anon(void)
{
    unsigned char *base = mmap(NULL, (size_t)PAGES * PG, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (base == MAP_FAILED)
        return NULL;
    for (int p = 0; p < PAGES; p++)
        ((uint64_t *)(base + (size_t)p * PG))[WRITER_WORD] = ORIGINAL;
    return base;
}

/* Anonymous pages shared with a fork child; the child is the writer or only keeps the old frames referenced. */
static int round_forked(enum writer_kind kind, uint64_t first)
{
    unsigned char *base = fill_anon();
    if (!base)
        return 0;
    uint64_t last = first + PAGES - 1;
    pid_t child = fork();
    if (child == 0) {
        if (kind == CHILD_WRITER)
            write_steps(CHILD_WRITER, first, last);
        wait_for(&board->checked, last);
        _exit(0);
    }
    if (child < 0)
        return 0;
    break_pages(base, first);
    waitpid(child, NULL, 0);
    munmap(base, (size_t)PAGES * PG);
    return 1;
}

/* Private file mapping: the reader maps the page-cache frame, the break copies it. */
static int round_filemap(int fd, uint64_t first)
{
    unsigned char *base = mmap(NULL, (size_t)PAGES * PG, PROT_READ | PROT_WRITE, MAP_PRIVATE, fd, 0);
    if (base == MAP_FAILED)
        return 0;
    break_pages(base, first);
    munmap(base, (size_t)PAGES * PG);
    return 1;
}

static int make_file(void)
{
    int fd = open(FILE_PATH, O_RDWR | O_CREAT | O_TRUNC, 0600);
    uint64_t page[PG / 8];
    for (int i = 0; i < PG / 8; i++)
        page[i] = ORIGINAL;
    for (int p = 0; fd >= 0 && p < PAGES; p++)
        if (write(fd, page, PG) != PG)
            return -1;
    return fd;
}

static long now_s(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec;
}

/* Runs rounds until the time is up or a stale read was seen. fd < 0 selects the forked anonymous variant. */
static void run_case(const char *name, enum writer_kind kind, int fd)
{
    memset((void *)board, 0, sizeof *board);
    pthread_t reader, writer;
    pthread_create(&reader, NULL, reader_main, &kind);
    if (kind == THREAD_WRITER)
        pthread_create(&writer, NULL, writer_main, NULL);
    uint64_t steps = 0;
    int ok = 1;
    for (long end = now_s() + RUN_SECONDS; ok && now_s() < end && !board->stale; steps += PAGES)
        ok = fd < 0 ? round_forked(kind, steps + 1) : round_filemap(fd, steps + 1);
    post(&board->quit, 1);
    pthread_join(reader, NULL);
    if (kind == THREAD_WRITER)
        pthread_join(writer, NULL);
    CHECK(name, ok && steps >= PAGES && !board->stale, "stale=%llu steps=%llu setup_ok=%d",
          (unsigned long long)board->stale, (unsigned long long)steps, ok);
}

int main(void)
{
    board = mmap(NULL, PG, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    int fd = make_file();
    if (board == MAP_FAILED || fd < 0) {
        FAIL("setup", "errno=%d", errno);
        return 0;
    }
    run_case("sibling_sees_anon_write", THREAD_WRITER, -1);
    run_case("child_write_stays_private", CHILD_WRITER, -1);
    run_case("sibling_sees_filemap_write", THREAD_WRITER, fd);
    unlink(FILE_PATH);
    return 0;
}
