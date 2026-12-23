// SPDX-License-Identifier: GPL-2.0-only
// Shared helpers of the compat32 guest tests. The programs are static, non-PIE 64-bit binaries, so
// all their code and static data lie below 4 GiB and can be reached from 32-bit code.
#ifndef COMPAT32_H
#define COMPAT32_H

#define _GNU_SOURCE
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <ucontext.h>
#include <unistd.h>

#define USER32_CS 0x23
#define USER_DS 0x2b
#define USER64_CS 0x33

// `struct user_desc` flag bits.
#define F_SEG32 1
#define F_CONTENTS_CODE 4
#define F_RO 8
#define F_PAGES 16
#define F_NOT_PRESENT 32

#define NR32_MODIFY_LDT 123
#define NR32_SET_THREAD_AREA 243
#define NR32_GET_THREAD_AREA 244
#define ARCH_SET_GS 0x1001
#define ARCH_SET_FS 0x1002
#define ARCH_GET_FS 0x1003

struct desc {
    uint32_t entry_number, base_addr, limit, flags;
};

// One visit to 32-bit code. Lives below 4 GiB; the 32-bit code gets its address in ebp.
struct c32 {
    uint64_t rsp64;            // 0
    uint32_t entry, cs;        // 8, 12
    uint32_t arg0, arg1, arg2; // 16, 20, 24
    uint32_t res, res2;        // 28, 32
    uint32_t stack[1024] __attribute__((aligned(16)));
};

void call32(struct c32 *c);
// The 32-bit blocks of code32.S; each ends with a far jump back to 64-bit code.
extern char c32_read_gs[], c32_int80[], c32_check_gs[], c32_wait_flag[], c32_spin[], c32_syscall[];
extern char c32_far_block[], c32_far_block_end[], ret64[];

static inline uint32_t low(const void *p) { return (uint32_t)(uintptr_t)p; }

static inline uint32_t run32(struct c32 *c, const char *block) {
    c->entry = low(block);
    c->cs = USER32_CS;
    call32(c);
    return c->res;
}

static inline long int80(long nr, long a, long b, long d) {
    long r;
    __asm__ volatile("int $0x80" : "=a"(r) : "a"(nr), "b"(a), "c"(b), "d"(d)
                     : "memory", "r8", "r9", "r10", "r11");
    return (int)r;
}

static inline long modify_ldt(int func, void *ptr, unsigned long count) {
    return syscall(SYS_modify_ldt, func, ptr, count);
}

// A flat-limit data segment over `base`.
static inline struct desc data_desc(uint32_t entry, const void *base) {
    struct desc d = {entry, low(base), 0xfffff, F_SEG32 | F_PAGES};
    return d;
}

static inline void load_gs(uint16_t sel) { __asm__ volatile("mov %0, %%gs" ::"r"(sel)); }
static inline uint16_t read_gs_sel(void) {
    uint16_t s;
    __asm__ volatile("mov %%gs, %0" : "=r"(s));
    return s;
}
static inline uint32_t gs_word(void) {
    uint32_t v;
    __asm__ volatile("movl %%gs:0, %0" : "=r"(v));
    return v;
}

// Access rights of a selector as ring 3 sees them, 0 when `lar` refuses it.
static inline uint32_t lar(uint16_t sel) {
    uint32_t rights = 0;
    uint8_t ok = 0;
    __asm__ volatile("lar %2, %0; setz %1" : "+r"(rights), "=q"(ok) : "r"((uint32_t)sel) : "cc");
    return ok ? rights : 0;
}

static const char *suite;

static inline void check(int ok, const char *name, long detail) {
    printf("T %s.%s %s %ld\n", suite, name, ok ? "PASS" : "FAIL", detail);
    fflush(stdout);
}

// Runs `fn(arg)` in a child. Returns the signal that killed it, or 0 for a normal exit 0, -1 otherwise.
static inline int child_signal(void (*fn)(long), long arg) {
    fflush(stdout);
    pid_t p = fork();
    if (p == 0) {
        fn(arg);
        _exit(0);
    }
    int st = 0;
    if (p < 0 || waitpid(p, &st, 0) != p) return -1;
    if (WIFSIGNALED(st)) return WTERMSIG(st);
    return WEXITSTATUS(st) == 0 ? 0 : -1;
}

#endif
