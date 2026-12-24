// Address-space operations on a large, fully touched mapping. They expose per-page costs
// (table walks, TLB flushes, frame accounting) that the 1 MiB tests hide.
#define SBMM_BYTES (64UL << 20)
#define SBMM_ROUNDS 8

static char *sbmm_map(void)
{
    char *mem = mmap(0, SBMM_BYTES, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (mem == MAP_FAILED)
        exit(14);
    for (size_t off = 0; off < SBMM_BYTES; off += PAGE)
        mem[off] = 1;
    return mem;
}

static void run_mprotect_64mib(long n)
{
    static char *mem;
    if (!mem)
        mem = sbmm_map();
    for (long i = 0; i < n; i++) {
        if (mprotect(mem, SBMM_BYTES, PROT_READ) || mprotect(mem, SBMM_BYTES, PROT_READ | PROT_WRITE))
            exit(15);
    }
}

// Only the munmap is timed; mapping and faulting the pages are setup.
static void sbmm_munmap(void)
{
    if (!selected("munmap_64mib"))
        return;
    long long spent = 0;
    for (int i = 0; i < SBMM_ROUNDS; i++) {
        char *mem = sbmm_map();
        long long t0 = now_ns();
        munmap(mem, SBMM_BYTES);
        spent += now_ns() - t0;
    }
    emit("munmap_64mib", (double)spent / SBMM_ROUNDS, SBMM_ROUNDS);
}

static void sbmm_run_all(void)
{
    measure("mprotect_64mib", run_mprotect_64mib, 4, 1, 2);
    sbmm_munmap();
    if (!selected("fork_64mib_exit_wait"))
        return;
    char *mem = sbmm_map();
    measure("fork_64mib_exit_wait", run_fork_threads, 20, 1, 1);
    munmap(mem, SBMM_BYTES);
}
