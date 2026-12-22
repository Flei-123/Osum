/* SPDX-License-Identifier: GPL-2.0-only */
/* Kernel guest test for WASM linear memory PROT_NONE|MAP_NORESERVE + incremental mprotect(RW). */
#define _GNU_SOURCE
#include <errno.h>
#include <setjmp.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#define WASM_PAGE (65536UL)
#define RES_6G    ((size_t)6ULL << 30)
#define LIN_4G    ((size_t)4ULL << 30)
/* Without gap reuse every round moves the bump pointer by 6 GiB: 96 rounds pass the 512 GiB user space. */
#define CHURN     96

static sigjmp_buf g_jmp;
static volatile sig_atomic_t g_in_probe = 0;
static struct sigaction g_sa;

static void segv_handler(int sig, siginfo_t *si, void *u) {
    (void)si;
    (void)u;
    sigaction(sig, &g_sa, NULL);
    if (g_in_probe) {
        g_in_probe = 0;
        siglongjmp(g_jmp, 1);
    }
    _exit(99);
}

static int faults_read(volatile unsigned char *p) {
    if (sigsetjmp(g_jmp, 1) == 0) {
        g_in_probe = 1;
        volatile unsigned char v = *p;
        (void)v;
        g_in_probe = 0;
        return 0;
    }
    return 1;
}

static int faults_write(volatile unsigned char *p) {
    if (sigsetjmp(g_jmp, 1) == 0) {
        g_in_probe = 1;
        *p = 0x5A;
        g_in_probe = 0;
        return 0;
    }
    return 1;
}

static void report(const char *name, int ok, const char *detail) {
    printf("WASMRES %s %s %s\n", name, ok ? "PASS" : "FAIL", detail ? detail : "");
    fflush(stdout);
}

#define GiB ((size_t)1 << 30)
#define PAGE_4K ((size_t)4096)

static unsigned char *reserve(size_t len) {
    return mmap(NULL, len, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
}

/* What Chromium/V8 do at start: probe a sandbox bigger than the 512 GiB user space (must fail cleanly), take a smaller one,
 * then several more pools, and commit pages above the first 64 GiB. */
static void chromium_reservations(void) {
    errno = 0;
    int refused = reserve(1380 * GiB) == MAP_FAILED && errno == ENOMEM;
    report("sandbox_probe_enomem", refused, refused ? "ok" : "oversized reservation was not refused");

    size_t len[] = {132 * GiB, 32 * GiB, 16 * GiB, 48 * GiB};
    unsigned char *r[4];
    int all = 1, committed = 1;
    for (int i = 0; i < 4; i++) {
        r[i] = reserve(len[i]);
        if (r[i] == MAP_FAILED) all = 0;
    }
    report("chromium_reserve_228g", all, all ? "ok" : "mmap failed");
    for (int i = 0; all && i < 4; i++) {
        unsigned char *last = r[i] + len[i] - PAGE_4K;
        if (mprotect(last, PAGE_4K, PROT_READ | PROT_WRITE) != 0) { committed = 0; break; }
        last[7] = (unsigned char)(i + 1);
        if (last[7] != (unsigned char)(i + 1)) committed = 0;
    }
    report("commit_above_64g", all && committed, "last page of every pool");
    for (int i = 0; i < 4; i++) if (r[i] != MAP_FAILED) munmap(r[i], len[i]);
}

/* V8 gives pages back with MAP_FIXED|PROT_NONE (also over pages never committed) and madvise on reserved ranges. */
static void decommit_and_advise(void) {
    unsigned char *base = reserve(16 * GiB);
    if (base == MAP_FAILED) { report("decommit_fixed", 0, "reserve failed"); return; }
    int ok = mprotect(base, 2 * WASM_PAGE, PROT_READ | PROT_WRITE) == 0;
    if (ok) base[0] = 0x5A;
    void *again = mmap(base, 2 * WASM_PAGE, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0);
    ok = ok && again == base && faults_read(base);
    ok = ok && mprotect(base, WASM_PAGE, PROT_READ | PROT_WRITE) == 0 && base[0] == 0;
    ok = ok && mmap(base + GiB, 8 * GiB, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0) == base + GiB;
    report("decommit_fixed", ok, ok ? "ok" : "decommit failed");
    int adv = madvise(base + 4 * GiB, 2 * WASM_PAGE, MADV_DONTNEED) == 0 && madvise(base, 2 * GiB, MADV_DONTNEED) == 0;
    report("madvise_reserved", adv, adv ? "ok" : "madvise on a reservation failed");
    munmap(base, 16 * GiB);
}

int main(void) {
    memset(&g_sa, 0, sizeof(g_sa));
    g_sa.sa_sigaction = segv_handler;
    g_sa.sa_flags = SA_SIGINFO | SA_NODEFER;
    sigemptyset(&g_sa.sa_mask);
    sigaction(SIGSEGV, &g_sa, NULL);
    sigaction(SIGBUS, &g_sa, NULL);

    errno = 0;
    unsigned char *base = mmap(NULL, RES_6G, PROT_NONE,
                               MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    if (base == MAP_FAILED) {
        report("reserve_6g", 0, "mmap failed");
        return 1;
    }
    report("reserve_6g", 1, "ok");

    /* Commit first 2 WASM pages (128 KiB) as RW. */
    errno = 0;
    int rc = mprotect(base, 2 * WASM_PAGE, PROT_READ | PROT_WRITE);
    int commit_ok = (rc == 0);
    if (commit_ok) {
        if (base[0] != 0 || base[WASM_PAGE] != 0 || base[2 * WASM_PAGE - 1] != 0)
            commit_ok = 0;
        base[0] = 0xA1;
        base[WASM_PAGE + 17] = 0xB2;
        base[2 * WASM_PAGE - 1] = 0xC3;
        if (base[0] != 0xA1 || base[WASM_PAGE + 17] != 0xB2 || base[2 * WASM_PAGE - 1] != 0xC3)
            commit_ok = 0;
    }
    report("commit_initial", commit_ok, commit_ok ? "ok" : "mprotect or data failed");

    /* Uncommitted tail and 4 GiB+ guard zone must fault. */
    int guard_ok = faults_read(base + 2 * WASM_PAGE)
                && faults_write(base + 2 * WASM_PAGE)
                && faults_read(base + LIN_4G)
                && faults_write(base + LIN_4G + 4096);
    report("guard_faults", guard_ok, guard_ok ? "ok" : "guard did not fault");

    /* Incremental memory.grow: commit pages 2..5 (256 KiB). */
    errno = 0;
    rc = mprotect(base + 2 * WASM_PAGE, 4 * WASM_PAGE, PROT_READ | PROT_WRITE);
    int grow_ok = (rc == 0);
    if (grow_ok) {
        if (base[0] != 0xA1 || base[2 * WASM_PAGE - 1] != 0xC3)
            grow_ok = 0;
        if (base[2 * WASM_PAGE] != 0 || base[6 * WASM_PAGE - 1] != 0)
            grow_ok = 0;
        base[2 * WASM_PAGE] = 0xD4;
        base[6 * WASM_PAGE - 1] = 0xE5;
        if (base[2 * WASM_PAGE] != 0xD4 || base[6 * WASM_PAGE - 1] != 0xE5)
            grow_ok = 0;
        if (!faults_write(base + 6 * WASM_PAGE))
            grow_ok = 0;
    }
    report("grow_incremental", grow_ok, grow_ok ? "ok" : "grow failed");

    /* Re-guard page 1 as PROT_NONE, verify fault, unlock again. */
    int reguard_ok = 0;
    if (mprotect(base + WASM_PAGE, WASM_PAGE, PROT_NONE) == 0
        && faults_read(base + WASM_PAGE)
        && faults_write(base + WASM_PAGE)
        && mprotect(base + WASM_PAGE, WASM_PAGE, PROT_READ | PROT_WRITE) == 0
        && !faults_read(base + WASM_PAGE)
        && base[WASM_PAGE + 17] == 0xB2) {
        reguard_ok = 1;
    }
    report("reguard_none", reguard_ok, reguard_ok ? "ok" : "reguard failed");

    /* Wrapping length must be rejected with ENOMEM. */
    errno = 0;
    rc = mprotect(base, (size_t)-4096UL, PROT_READ | PROT_WRITE);
    int ovf_ok = (rc == -1 && errno == ENOMEM);
    report("overflow_rejected", ovf_ok, ovf_ok ? "ok" : "overflow not rejected");

    /* Strict non-LIFO churn: alloc A, alloc B (anchor), unmap A, then cycle CHURN x (2 x 6 GiB) while B stays pinned. */
    int reuse_ok = 1;
    unsigned char *a0 = mmap(NULL, RES_6G, PROT_NONE,
                             MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    unsigned char *b0 = mmap(NULL, RES_6G, PROT_NONE,
                             MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    if (a0 == MAP_FAILED || b0 == MAP_FAILED) {
        reuse_ok = 0;
    } else {
        munmap(a0, RES_6G);
        for (int i = 0; i < CHURN; i++) {
            unsigned char *c = mmap(NULL, RES_6G, PROT_NONE,
                                    MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
            unsigned char *d = mmap(NULL, RES_6G, PROT_NONE,
                                    MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
            if (c == MAP_FAILED || d == MAP_FAILED) {
                reuse_ok = 0;
                if (c != MAP_FAILED) munmap(c, RES_6G);
                if (d != MAP_FAILED) munmap(d, RES_6G);
                break;
            }
            if (mprotect(c, WASM_PAGE, PROT_READ | PROT_WRITE) != 0 ||
                mprotect(d, WASM_PAGE, PROT_READ | PROT_WRITE) != 0) {
                reuse_ok = 0;
                munmap(c, RES_6G);
                munmap(d, RES_6G);
                break;
            }
            c[0] = (unsigned char)(i + 1);
            d[0] = (unsigned char)(i + 2);
            if (c[0] != (unsigned char)(i + 1) || d[0] != (unsigned char)(i + 2)) {
                reuse_ok = 0;
            }
            munmap(c, RES_6G);
            munmap(d, RES_6G);
        }
        munmap(b0, RES_6G);
    }
    report("nonlifo_reuse", reuse_ok, reuse_ok ? "ok" : "reuse failed");

    int unmap_ok = (munmap(base, RES_6G) == 0);
    report("unmap_clean", unmap_ok, unmap_ok ? "ok" : "munmap failed");
    chromium_reservations();
    decommit_and_advise();
    printf("WASMRES-DONE\n");
    fflush(stdout);
    return 0;
}
