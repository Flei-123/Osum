// SPDX-License-Identifier: GPL-2.0-only
// osumrun -- runs an unmodified OrientOS user ELF on a Linux host.
//
// The OrientOS system call ABI is Linux's (rax = number, rdi rsi rdx r10 r8 r9), so the program's own machine
// code runs natively. A seccomp filter turns every system call the program makes into SIGSYS; the handler
// either forwards it to the host kernel or answers it itself (window server, action bus, device nodes).
// Calls made by this runner (its own text range) are never trapped.
//
//   osumrun <fixture-root> <elf> [arg ...]   environment: see env.c / wm.c
#define _GNU_SOURCE
#include <elf.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <ucontext.h>
#include <unistd.h>

#include "emu.h"

// Layout the OrientOS loader gives a process (kernel/ldr/elf.fi, kernel/sched/proc/procspace.fi).
#define PRIVATE_PAGE 0x40000000UL
#define ARGS_BASE 0x535FF000UL
#define STACK_BYTES (8UL << 20)
#define ARGS_ENV_OFF 2048
#define ARGS_STR_OFF 512

extern char __executable_start, etext;

static void on_sigsys(int sig, siginfo_t *si, void *uc_) {
    (void)sig;
    (void)si;
    ucontext_t *uc = uc_;
    greg_t *g = uc->uc_mcontext.gregs;
    g[REG_RAX] = emu_syscall(g[REG_RAX], g[REG_RDI], g[REG_RSI], g[REG_RDX], g[REG_R10], g[REG_R8], g[REG_R9]);
}

static void install_filter(void) {
    uint64_t lo = (uint64_t)&__executable_start, hi = (uint64_t)&etext;
    if ((lo >> 32) != (hi >> 32)) {
        fprintf(stderr, "osumrun: runner text crosses a 4 GiB boundary\n");
        exit(2);
    }
    const uint32_t ip_lo = offsetof(struct seccomp_data, instruction_pointer);
    const uint32_t ip_hi = ip_lo + 4;
    struct sock_filter f[] = {
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, ip_hi),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, (uint32_t)(lo >> 32), 0, 5),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, ip_lo),
        BPF_JUMP(BPF_JMP | BPF_JGE | BPF_K, (uint32_t)lo, 0, 3),
        BPF_JUMP(BPF_JMP | BPF_JGE | BPF_K, (uint32_t)hi, 2, 0),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_TRAP),
    };
    // layout: 0 ld hi; 1 jeq -> next else +5 (to TRAP at 7); 2 ld lo; 3 jge lo -> next else +3 (to TRAP);
    // 4 jge hi -> +2 (TRAP at 7) else next; 5 allow
    struct sock_fprog prog = { .len = sizeof f / sizeof f[0], .filter = f };
    if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0 || prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &prog) != 0) {
        perror("osumrun: seccomp");
        exit(2);
    }
}

static void *map_fixed(uint64_t addr, uint64_t len, int prot) {
    uint64_t base = addr & ~4095UL;
    uint64_t end = (addr + len + 4095) & ~4095UL;
    void *p = mmap((void *)base, end - base, prot, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
    if (p == MAP_FAILED) {
        fprintf(stderr, "osumrun: cannot map %#lx+%#lx: %s\n", base, end - base, strerror(errno));
        exit(2);
    }
    return p;
}

static uint64_t load_elf(const char *path) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        perror(path);
        exit(2);
    }
    struct stat st;
    fstat(fd, &st);
    uint8_t *img = malloc(st.st_size);
    if (read(fd, img, st.st_size) != st.st_size) {
        perror("read elf");
        exit(2);
    }
    close(fd);
    Elf64_Ehdr *eh = (Elf64_Ehdr *)img;
    if (memcmp(eh->e_ident, ELFMAG, SELFMAG) != 0 || eh->e_machine != EM_X86_64) {
        fprintf(stderr, "osumrun: %s is not an x86-64 ELF\n", path);
        exit(2);
    }
    Elf64_Phdr *ph = (Elf64_Phdr *)(img + eh->e_phoff);
    for (int i = 0; i < eh->e_phnum; i++) {
        if (ph[i].p_type != PT_LOAD) continue;
        // Pages of different segments never share a page (user.ld), so one mapping per segment is exact.
        uint64_t va = ph[i].p_vaddr;
        map_fixed(va, ph[i].p_memsz, PROT_READ | PROT_WRITE | PROT_EXEC);
        memcpy((void *)va, img + ph[i].p_offset, ph[i].p_filesz);
    }
    uint64_t entry = eh->e_entry;
    free(img);
    return entry;
}

// The argument block the loader leaves at ARGS_BASE: argc, argv[], strings; env count at +2048 (kernel/user/ulib.fi).
static void build_args(int argc, char **argv) {
    uint8_t *page = map_fixed(ARGS_BASE, 4096, PROT_READ | PROT_WRITE);
    uint64_t *w = (uint64_t *)page;
    w[0] = argc;
    uint32_t at = ARGS_STR_OFF;
    for (int i = 0; i < argc; i++) {
        size_t n = strlen(argv[i]) + 1;
        memcpy(page + at, argv[i], n);
        w[1 + i] = ARGS_BASE + at;
        at += n;
    }
    *(uint64_t *)(page + ARGS_ENV_OFF) = 0;
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "usage: osumrun <fixture-root> <elf> [arg ...]\n");
        return 2;
    }
    const char *root = argv[1];
    uint64_t entry = load_elf(argv[2]);
    map_fixed(PRIVATE_PAGE, 4096, PROT_READ | PROT_WRITE);
    map_fixed(ARGS_BASE - STACK_BYTES, STACK_BYTES, PROT_READ | PROT_WRITE);
    build_args(argc - 2, argv + 2);
    emu_init();
    if (chroot(root) != 0 || chdir("/") != 0) {
        perror("osumrun: chroot");
        return 2;
    }
    static char altstack[1 << 16];
    stack_t ss = { .ss_sp = altstack, .ss_size = sizeof altstack };
    sigaltstack(&ss, NULL);
    struct sigaction sa = { .sa_sigaction = on_sigsys, .sa_flags = SA_SIGINFO | SA_ONSTACK | SA_NODEFER };
    sigemptyset(&sa.sa_mask);
    sigaction(SIGSYS, &sa, NULL);
    install_filter();
    // Jump into the program the way crt.s expects: rdi = argument block, rsp 16-aligned just under the args page.
    __asm__ volatile("mov %0, %%rsp\n\t"
                     "xor %%ebp, %%ebp\n\t"
                     "mov %1, %%rdi\n\t"
                     "jmp *%2\n\t"
                     :
                     : "r"(ARGS_BASE - 64), "r"((uint64_t)ARGS_BASE), "r"(entry)
                     : "memory", "rdi");
    __builtin_unreachable();
}
