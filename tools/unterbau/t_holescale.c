#define TNAME "holescale"
#include "t.h"
#include <stdlib.h>
#include <sys/mman.h>

/* Once the bump mark of the big mmap region (232 MB) is used up, every mmap searches for a free hole. That search used to walk the
 * region page by page (59k pages, ~4 table reads each) on EVERY call: a process with ~45k mappings crawled (r1914, shmdiag hung 150 s). */
#define PG 4096UL
#define MAPS 60000
#define LATE 10000
#define HOLES 10000
/* Generous: a plain mmap + first touch costs ~35k cycles here; the linear scan needed millions. */
#define MAX_CYCLES_PER_MAP 400000ULL

static void *maps[MAPS];
static void *again[HOLES];
static void *freed_at[HOLES];

static int cmp_ptr(const void *a, const void *b)
{
    void *x = *(void *const *)a, *y = *(void *const *)b;
    return x < y ? -1 : x > y;
}

static unsigned long long now(void)
{
    return __builtin_ia32_rdtsc();
}

static void *map_pages(unsigned long pages)
{
    void *p = mmap(NULL, pages * PG, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (p != MAP_FAILED) *(volatile char *)p = 1;
    return p;
}

/* Maps `count` runs of `pages` into out[]; returns the number that worked and the cycles per mapping in *per_map. */
static int map_many(void **out, int count, unsigned long pages, unsigned long long *per_map)
{
    unsigned long long t0 = now();
    int done = 0;
    while (done < count) {
        void *p = map_pages(pages);
        if (p == MAP_FAILED) break;
        out[done++] = p;
    }
    *per_map = done ? (now() - t0) / done : 0;
    return done;
}

int main(void)
{
    unsigned long long early, late, per;
    int n = map_many(maps, MAPS - LATE, 1, &early);
    PASS("cycles_per_map_early", "%llu", early);
    int m = map_many(maps + n, LATE, 1, &late);
    n += m;
    CHECK("fill", n == MAPS && m == LATE, "mapped %d of %d, errno=%d", n, MAPS, errno);
    PASS("cycles_per_map_late", "%llu", late);
    CHECK("late_maps_fast", n == MAPS && late <= MAX_CYCLES_PER_MAP, "%llu cycles per map after %d mappings, limit %llu", late, MAPS - LATE, MAX_CYCLES_PER_MAP);

    /* Free every other page of the first 2 * HOLES: HOLES single-page holes, none two pages long. */
    int freed = 0;
    for (int i = 0; i < 2 * HOLES; i += 2) {
        freed_at[i / 2] = maps[i];
        if (munmap(maps[i], PG) == 0) { maps[i] = NULL; freed++; }
    }
    CHECK("alternate_unmap", freed == HOLES, "freed=%d of %d", freed, HOLES);

    int got = map_many(again, HOLES, 2, &per);
    CHECK("two_page_maps", got == HOLES, "mapped %d of %d, errno=%d", got, HOLES, errno);
    PASS("cycles_per_two_page_map", "%llu", per);
    CHECK("two_page_maps_fast", got == HOLES && per <= MAX_CYCLES_PER_MAP, "%llu cycles per map, limit %llu", per, MAX_CYCLES_PER_MAP);

    /* The single-page holes are all still there and usable (first fit: nearly all of the new pages land in them; a few free pages
     * elsewhere in the region are fair game too). */
    got = map_many(again, HOLES, 1, &per);
    qsort(freed_at, HOLES, sizeof freed_at[0], cmp_ptr);
    int reused = 0;
    for (int i = 0; i < got; i++) {
        if (bsearch(&again[i], freed_at, HOLES, sizeof freed_at[0], cmp_ptr)) reused++;
    }
    CHECK("hole_maps", got == HOLES && reused >= HOLES - HOLES / 100, "mapped %d of %d (%d in a freed hole), errno=%d", got, HOLES, reused, errno);
    PASS("cycles_per_hole_map", "%llu", per);
    CHECK("hole_maps_fast", got == HOLES && per <= MAX_CYCLES_PER_MAP, "%llu cycles per map, limit %llu", per, MAX_CYCLES_PER_MAP);
    return 0;
}
