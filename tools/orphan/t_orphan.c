/* SPDX-License-Identifier: GPL-2.0-only
 * t_orphan.c -- guest half of the orphan gate (tools/orphan/run.sh). "prep" writes the file that must survive, "hold" leaves files without a name that are still
 * open or mapped and then waits for the host to cut the power; "churn" creates and removes names after the next boot.
 */
#define TNAME "orphan"
#include "../unterbau/t.h"
#include <fcntl.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/stat.h>

#define KEEP_PATH "/w/keep"
#define PAGE 4096
#define SMALL_PAGES 3
#define MAPPED_PAGES 64
/* larger than one journal transaction can free at once */
#define LARGE_PAGES 2048
#define KEEP_PAGES 16
/* the sweep looks at 64 inodes per create or remove: enough calls to pass the 1024 inodes of the test volume */
#define CHURN 64

static int make_file(const char *path, int pages, int fill)
{
    char page[PAGE];
    int f = open(path, O_CREAT | O_TRUNC | O_RDWR, 0644);
    memset(page, fill, sizeof page);
    for (int i = 0; f >= 0 && i < pages; i++)
        if (write(f, page, sizeof page) != sizeof page) return -1;
    return f;
}

static void orphan_of(const char *tag, const char *path, int f)
{
    struct stat st;
    if (f < 0 || fstat(f, &st) != 0 || unlink(path) != 0) { FAIL(tag, "errno=%d", errno); return; }
    PASS(tag, "ino=%llu", (unsigned long long)st.st_ino);
}

static int churn(void);

static int prep(void)
{
    close(make_file(KEEP_PATH, KEEP_PAGES, 'k'));
    return churn();
}

static int hold(void)
{
    orphan_of("small", "/w/small", make_file("/w/small", SMALL_PAGES, 's'));
    orphan_of("large", "/w/large", make_file("/w/large", LARGE_PAGES, 'l'));
    int f = make_file("/w/mapped", MAPPED_PAGES, 'm');
    char *p = mmap(0, MAPPED_PAGES * PAGE, PROT_READ | PROT_WRITE, MAP_SHARED, f, 0);
    orphan_of("mapped", "/w/mapped", f);
    close(f);
    if (p == MAP_FAILED) FAIL("mmap", "errno=%d", errno);
    sync();
    PASS("ready");
    for (;;) pause();
}

static int churn(void)
{
    for (int i = 0; i < CHURN; i++) {
        close(make_file("/w/churn", 1, 'c'));
        unlink("/w/churn");
    }
    sync();
    PASS("churned");
    return 0;
}

int main(int argc, char **argv)
{
    if (argc > 1 && strcmp(argv[1], "prep") == 0) return prep();
    if (argc > 1 && strcmp(argv[1], "churn") == 0) return churn();
    return hold();
}
