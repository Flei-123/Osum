/* SPDX-License-Identifier: GPL-2.0-only
 * Ways a JIT gets executable memory. GStreamer's ORC maps one unlinked file twice (write here, run there). */
#define TNAME "execmap"
#include "t.h"
#include <fcntl.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/wait.h>

#define SIZE 65536

/* mov eax, 42; ret */
static const unsigned char CODE[] = {0xb8, 42, 0, 0, 0, 0xc3};

/* Runs in a child: a fault must fail one check, not end the test. */
static int runs(void *code)
{
    int child = fork();
    if (child == 0)
        _exit(((int (*)(void))code)());
    int st = 0;
    waitpid(child, &st, 0);
    return WIFEXITED(st) && WEXITSTATUS(st) == 42;
}

static void dual(const char *name, int fd)
{
    if (fd < 0 || ftruncate(fd, SIZE)) {
        CHECK(name, 0, "no file errno=%d", errno);
        return;
    }
    unsigned char *rx = mmap(NULL, SIZE, PROT_READ | PROT_EXEC, MAP_SHARED, fd, 0);
    unsigned char *rw = mmap(NULL, SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (rx == MAP_FAILED || rw == MAP_FAILED) {
        CHECK(name, 0, "mmap errno=%d", errno);
        return;
    }
    memcpy(rw, CODE, sizeof CODE);
    CHECK(name, runs(rx), "rx=%p byte=%x", (void *)rx, rx[0]);
    munmap(rx, SIZE);
    munmap(rw, SIZE);
    close(fd);
}

static void shared_mprotect(void)
{
    int fd = memfd_create("jit", MFD_CLOEXEC);
    (void)!ftruncate(fd, SIZE);
    unsigned char *p = mmap(NULL, SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    memcpy(p, CODE, sizeof CODE);
    mprotect(p, SIZE, PROT_READ | PROT_EXEC);
    CHECK("shared_mprotect_exec", runs(p), "p=%p", (void *)p);
    unsigned char *data = mmap(NULL, SIZE, PROT_READ, MAP_SHARED, fd, 0);
    CHECK("shared_without_exec_faults", !runs(data), "p=%p", (void *)data);
}

/* A shared mapping changes rights before every page was touched. */
static void untouched_mprotect(void)
{
    int fd = memfd_create("jit", MFD_CLOEXEC);
    (void)!ftruncate(fd, SIZE);
    unsigned char *p = mmap(NULL, SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    p[0] = 1;
    int r = mprotect(p, SIZE, PROT_READ);
    CHECK("mprotect_untouched_shared", r == 0 && p[0] == 1 && p[SIZE - 1] == 0, "r=%d errno=%d", r, errno);
}

static int unlinked_file(const char *template)
{
    char path[64];
    strcpy(path, template);
    int fd = mkstemp(path);
    if (fd >= 0)
        unlink(path);
    return fd;
}

int main(void)
{
    dual("dual_tmp_file", unlinked_file("/tmp/orcexec.XXXXXX"));
    dual("dual_memfd", memfd_create("jit", MFD_CLOEXEC));

    shared_mprotect();
    untouched_mprotect();

    unsigned char *p = mmap(NULL, SIZE, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK("anon_rwx_map", p != MAP_FAILED, "errno=%d", errno);
    memcpy(p, CODE, sizeof CODE);
    CHECK("anon_rwx_runs", runs(p), "p=%p", (void *)p);

    p = mmap(NULL, SIZE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    memcpy(p, CODE, sizeof CODE);
    mprotect(p, SIZE, PROT_READ | PROT_EXEC);
    CHECK("anon_mprotect_exec", runs(p), "p=%p", (void *)p);
    return 0;
}
