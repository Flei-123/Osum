/* Addresses of shared mappings whose pages are entered at once (shared files, driver buffers). They only ever moved the bump mark of the
 * 232 MB big region down; once it was used up, they went to the arena of the lazy mappings, whose search did not count them: the second
 * one got the same address and ENOMEM. Firefox died of it after a few thousand 64 KiB GPU buffers. */
#define TNAME "shmreuse"
#include "t.h"
#include <fcntl.h>
#include <sys/mman.h>

#define KIB 1024UL
#define MIB (1024UL * KIB)
#define PATH "/tmp/shmreuse.dat"
#define BUFFER (64 * KIB)
#define ROUNDS 3000 /* two buffers a round: 375 MB of addresses, more than the big region has */
#define LARGE (8 * MIB)
#define HELD 48 /* 384 MB at the same time */

static unsigned char *map_file(int fd, unsigned long len)
{
    return mmap(0, len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
}

static void check_cycle(int fd)
{
    int round = 0;
    const char *why = "";
    for (; round < ROUNDS; round++) {
        unsigned char *a = map_file(fd, BUFFER);
        unsigned char *b = map_file(fd, BUFFER);
        if (a == MAP_FAILED || b == MAP_FAILED) { why = "mmap refused"; break; }
        a[5] = (unsigned char)round;
        if (a == b || b[5] != (unsigned char)round) { why = "the two mappings differ"; break; }
        if (munmap(a, BUFFER) != 0 || munmap(b, BUFFER) != 0) { why = "munmap refused"; break; }
    }
    CHECK("addresses_come_back", round == ROUNDS, "round %d: %s, errno=%d", round, why, errno);
}

static void check_held(int fd)
{
    static unsigned char *held[HELD];
    int n = 0;
    while (n < HELD && (held[n] = map_file(fd, LARGE)) != MAP_FAILED) n++;
    CHECK("more_than_the_big_region", n == HELD, "%d of %d mappings, errno=%d", n, HELD, errno);
    int wrong = 0;
    if (n > 0) held[0][LARGE - 1] = 77;
    for (int i = 0; i < n; i++) wrong += held[i][LARGE - 1] != 77;
    CHECK("all_show_the_object", n > 0 && wrong == 0, "%d of %d wrong", wrong, n);
    int kept = 0;
    for (int i = 0; i < n; i++) kept += munmap(held[i], LARGE) != 0;
    CHECK("held_unmap", kept == 0, "%d not unmapped", kept);
}

int main(void)
{
    int fd = open(PATH, O_RDWR | O_CREAT | O_TRUNC, 0644);
    if (fd < 0 || ftruncate(fd, LARGE) != 0) { FAIL("setup", "errno=%d", errno); return 0; }
    check_cycle(fd);
    check_held(fd);
    check_cycle(fd);
    close(fd);
    unlink(PATH);
    return 0;
}
