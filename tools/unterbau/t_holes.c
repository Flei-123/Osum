/* SPDX-License-Identifier: GPL-2.0-only
 * t_holes.c -- lseek(SEEK_DATA / SEEK_HOLE) on sparse, dense and mapped files.
 */
#define TNAME "holes"
#include "t.h"
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>

#define F "/w/holes"
#define BS 512
#define MB (1L << 20)

static void sparse(void)
{
    int f = open(F, O_CREAT | O_TRUNC | O_RDWR, 0644);
    (void)!ftruncate(f, MB);
    (void)!pwrite(f, "x", 1, 0);
    (void)!pwrite(f, "y", 1, MB / 2);
    CHECK("hole_after_data", lseek(f, 0, SEEK_HOLE) == BS, "pos=%ld errno=%d", (long)lseek(f, 0, SEEK_HOLE), errno);
    CHECK("next_data", lseek(f, BS, SEEK_DATA) == MB / 2, "pos=%ld", (long)lseek(f, BS, SEEK_DATA));
    CHECK("inside_data", lseek(f, 7, SEEK_DATA) == 7, "pos=%ld", (long)lseek(f, 7, SEEK_DATA));
    CHECK("position_moved", lseek(f, 0, SEEK_CUR) == 7, "pos=%ld", (long)lseek(f, 0, SEEK_CUR));
    errno = 0;
    CHECK("no_data_left", lseek(f, MB / 2 + BS, SEEK_DATA) == -1 && errno == ENXIO, "errno=%d", errno);
    errno = 0;
    CHECK("past_end", lseek(f, MB, SEEK_HOLE) == -1 && errno == ENXIO, "errno=%d", errno);
    close(f);
}

static void dense(void)
{
    char page[4096];
    memset(page, 'd', sizeof page);
    int f = open(F, O_CREAT | O_TRUNC | O_RDWR, 0644);
    (void)!write(f, page, sizeof page);
    CHECK("dense_hole_is_end", lseek(f, 0, SEEK_HOLE) == sizeof page, "pos=%ld", (long)lseek(f, 0, SEEK_HOLE));
    close(f);
}

static void mapped(void)
{
    int f = open(F, O_CREAT | O_TRUNC | O_RDWR, 0644);
    (void)!ftruncate(f, MB);
    char *p = mmap(0, MB, PROT_READ | PROT_WRITE, MAP_SHARED, f, 0);
    if (p == MAP_FAILED) { FAIL("mapped_write_is_data", "mmap errno=%d", errno); return; }
    p[MB / 2] = 'm';
    CHECK("mapped_write_is_data", lseek(f, MB / 2, SEEK_DATA) == MB / 2, "pos=%ld errno=%d", (long)lseek(f, MB / 2, SEEK_DATA), errno);
    munmap(p, MB);
    close(f);
    unlink(F);
}

static void xattr_family(void)
{
    /* the *at entries answer like setxattr: "not supported", so a program takes its fallback */
    for (long nr = 463; nr <= 466; nr++) {
        errno = 0;
        long r = syscall(nr, -1L, 0L, 0L, 0L, 0L, 0L);
        if (r != -1 || errno != EOPNOTSUPP) { FAIL("xattrat_unsupported", "nr=%ld r=%ld errno=%d", nr, r, errno); return; }
    }
    PASS("xattrat_unsupported");
}

int main(void)
{
    xattr_family();
    sparse();
    dense();
    mapped();
    PASS("end");
    return 0;
}
