/* SPDX-License-Identifier: GPL-2.0-only
 * t_unlinked.c -- a file without a name lives on while a descriptor or a mapping holds it, and a large shared mapping
 * costs only the pages that are touched.
 */
#define TNAME "unlinked"
#include "t.h"
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>

#define BIG (6UL << 30)
#define F "/tmp/unl"

static int make_file(const char *path, size_t pages)
{
    int f = open(path, O_CREAT | O_TRUNC | O_RDWR, 0644);
    char page[4096];
    for (size_t i = 0; i < pages; i++) { memset(page, 'a' + (int)(i % 26), sizeof page); (void)!write(f, page, sizeof page); }
    return f;
}

static void read_after_unlink(void)
{
    int f = make_file(F "1", 3);
    unlink(F "1");
    int other = make_file(F "2", 3);
    char c = 0;
    ssize_t n = pread(f, &c, 1, 4096);
    CHECK("read_after_unlink", n == 1 && c == 'b', "n=%zd c=%d errno=%d", n, c, errno);
    close(f); close(other); unlink(F "2");
}

static void map_after_unlink(void)
{
    int f = make_file(F "3", 600);
    char *p = mmap(0, 600 * 4096, PROT_READ | PROT_WRITE, MAP_SHARED, f, 0);
    close(f);
    unlink(F "3");
    int other = make_file(F "4", 600);
    int ok = p != MAP_FAILED && p[0] == 'a' && p[599 * 4096] == 'a' + 599 % 26;
    CHECK("map_after_unlink", ok, "p=%p last=%d", p, p == MAP_FAILED ? 0 : p[599 * 4096]);
    close(other); unlink(F "4");
}

static void huge_sparse_map(void)
{
    int f = open(F "5", O_CREAT | O_TRUNC | O_RDWR, 0644);
    if (ftruncate(f, BIG) != 0) { FAIL("huge_sparse_map", "ftruncate errno=%d", errno); return; }
    (void)!pwrite(f, "Z", 1, BIG - 1);
    char *p = mmap(0, BIG, PROT_READ | PROT_WRITE, MAP_SHARED, f, 0);
    if (p == MAP_FAILED) { FAIL("huge_sparse_map", "mmap errno=%d", errno); return; }
    p[BIG / 2] = 'm';
    char c = 0;
    (void)!pread(f, &c, 1, BIG / 2);
    CHECK("huge_sparse_map", p[BIG - 1] == 'Z' && c == 'm', "last=%d mid=%d", p[BIG - 1], c);
    munmap(p, BIG); close(f); unlink(F "5");
}

int main(void)
{
    read_after_unlink();
    map_after_unlink();
    huge_sparse_map();
    PASS("end");
    return 0;
}
