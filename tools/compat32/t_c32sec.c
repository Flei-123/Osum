// SPDX-License-Identifier: GPL-2.0-only
// Negative tests: ring 3 must not get a system, gate, 64-bit or ring 0 descriptor, and no selector,
// forged context or stray instruction may do worse than kill the program.
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <sys/prctl.h>
#include "compat32.h"

static struct c32 ctx;
static struct desc desc;
static uint32_t word = 1;

// The rights `lar` reports: type/S/DPL/P in bits 8..15, L in bit 21.
#define RIGHTS_S (1u << 12)
#define RIGHTS_DPL3 (3u << 13)
#define RIGHTS_L (1u << 21)

// An installed descriptor must be a user code or data segment, never 64-bit.
static int harmless(uint16_t sel) {
    uint32_t r = lar(sel);
    if (r == 0) return 1;
    return (r & RIGHTS_S) && (r & RIGHTS_DPL3) == RIGHTS_DPL3 && !(r & RIGHTS_L);
}

static const uint32_t bases[] = {0, 0xffffffff, 0x00a0f000, 0xffe0ffff};
static const uint32_t limits[] = {0, 0xffffffff, 0x000fffff, 0x0000ffff};

static void sweep_ldt(int func) {
    static uint64_t entry[1];
    int installed = 0, bad = 0;
    for (uint32_t flags = 0; flags < 256; flags++) {
        for (int i = 0; i < 4; i++) {
            struct desc d = {0, bases[i], limits[i], flags | (i == 1 ? 0xffffff00u : 0)};
            desc = d;
            if (modify_ldt(func, &desc, sizeof desc) != 0) continue;
            installed++;
            modify_ldt(0, entry, sizeof entry);
            uint64_t e = entry[0];
            // S = 1, DPL = 3, L = 0 for every non-empty entry.
            if (e && (!(e >> 44 & 1) || (e >> 45 & 3) != 3 || (e >> 53 & 1))) bad++;
            if (!harmless(7)) bad++;
        }
    }
    check(installed > 0 && bad == 0, func == 1 ? "ldt_sweep_old_mode" : "ldt_sweep", bad);
}

static void sweep_tls(void) {
    int installed = 0, bad = 0;
    for (uint32_t flags = 0; flags < 256; flags++) {
        for (int i = 0; i < 4; i++) {
            struct desc d = {14, bases[i], limits[i], flags};
            desc = d;
            if (int80(NR32_SET_THREAD_AREA, low(&desc), 0, 0) != 0) continue;
            installed++;
            if (!harmless(14 * 8 + 3)) bad++;
        }
    }
    check(installed > 0 && bad == 0, "tls_sweep", bad);
}

static void bad_requests(void) {
    static const uint32_t entries[] = {0, 1, 2, 5, 6, 8, 10, 11, 15, 16, 8192};
    int accepted = 0;
    for (unsigned i = 0; i < sizeof entries / sizeof *entries; i++) {
        desc = data_desc(entries[i], &word);
        accepted += int80(NR32_SET_THREAD_AREA, low(&desc), 0, 0) == 0;
    }
    check(accepted == 0, "tls_outside_its_slots_refused", accepted);
    desc = data_desc(8192, &word);
    check(modify_ldt(0x11, &desc, sizeof desc) == -1, "ldt_index_out_of_range", 0);
    desc = data_desc(0, &word);
    check(modify_ldt(0x11, &desc, 8) == -1, "ldt_wrong_size", 0);
    desc.flags = 0; // a 16-bit data segment
    check(modify_ldt(0x11, &desc, sizeof desc) == -1, "ldt_16bit_refused", 0);
    check(modify_ldt(0x11, (void *)0xffff800000000000ul, sizeof desc) == -1, "ldt_kernel_pointer_refused", 0);
    check(modify_ldt(0, (void *)0xffff800000000000ul, 64) == -1, "ldt_read_into_kernel_refused", 0);
    check(int80(NR32_SET_THREAD_AREA, 8, 0, 0) == -14, "tls_bad_pointer_is_efault", 0);
}

static void load_fs_sel(long sel) { __asm__ volatile("mov %0, %%fs" ::"r"((uint16_t)sel)); }
static void load_ds_sel(long sel) { __asm__ volatile("mov %0, %%ds" ::"r"((uint16_t)sel)); }
static void far_jump(long sel) {
    __asm__ volatile("pushq %0\n\tleaq 1f(%%rip), %%rax\n\tpushq %%rax\n\tlretq\n1:" ::"r"(sel) : "rax", "memory");
}

static void kernel_selectors(void) {
    // Kernel code and data, the TSS and LDT system descriptors, the unused slot behind them.
    static const long sels[] = {0x08, 0x0b, 0x10, 0x13, 0x40, 0x43, 0x50, 0x53, 0x7b, 0x83};
    int fs = 0, ds = 0, jump = 0, n = sizeof sels / sizeof *sels;
    for (int i = 0; i < n; i++) {
        fs += child_signal(load_fs_sel, sels[i]) == SIGSEGV;
        ds += child_signal(load_ds_sel, sels[i]) == SIGSEGV;
        jump += child_signal(far_jump, sels[i]) == SIGSEGV;
    }
    check(fs == n, "kernel_selector_into_fs_faults", fs);
    check(ds == n, "kernel_selector_into_ds_faults", ds);
    check(jump == n, "far_jump_to_kernel_selector_faults", jump);
}

static uint64_t forged_value;
static int forged_reg;

static void forge(int sig, siginfo_t *si, void *ucv) {
    ((ucontext_t *)ucv)->uc_mcontext.gregs[forged_reg] = forged_value;
}

static void return_to_forged(long value) {
    struct sigaction sa = {0};
    sa.sa_sigaction = forge;
    sa.sa_flags = SA_SIGINFO;
    sigaction(SIGUSR1, &sa, 0);
    forged_value = value;
    raise(SIGUSR1);
}

static void forged_contexts(void) {
    static const uint64_t cs[] = {0x08, 0x10, 0x18, 0x40, 0x50, 0x2b, 0x00, 0x3b, 0x07};
    static const uint64_t ss[] = {0x08, 0x10, 0x23, 0x33, 0x40, 0x07};
    int good = 0, n = sizeof cs / sizeof *cs, m = sizeof ss / sizeof *ss;
    forged_reg = REG_CSGSFS;
    for (int i = 0; i < n; i++) good += child_signal(return_to_forged, cs[i] | (0x2bull << 48)) == SIGSEGV;
    check(good == n, "sigreturn_with_bad_cs_faults", good);
    good = 0;
    for (int i = 0; i < m; i++) good += child_signal(return_to_forged, USER64_CS | (ss[i] << 48)) == SIGSEGV;
    check(good == m, "sigreturn_with_bad_ss_faults", good);
    forged_reg = REG_RIP;
    int s = child_signal(return_to_forged, 0x800000000000ul);
    check(s == SIGSEGV, "sigreturn_to_non_canonical_rip_faults", s);
}

static void non_canonical_handler(long unused) {
    signal(SIGUSR1, (void (*)(int))0x800000000000ul);
    raise(SIGUSR1);
}

static void int_vector(long v) {
    if (v == 0x81) __asm__ volatile("int $0x81");
    if (v == 14) __asm__ volatile("int $14");
    if (v == 32) __asm__ volatile("int $32");
}
static void do_sysenter(long unused) { __asm__ volatile("sysenter"); }

static void compat_syscall(long unused) {
    if ((int)run32(&ctx, c32_syscall) != -38) _exit(1);
}

static void seccomp_int80(long unused) {
    static struct sock_filter allow[] = {{BPF_RET | BPF_K, 0, 0, SECCOMP_RET_ALLOW}};
    struct sock_fprog prog = {1, allow};
    prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0);
    if (prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &prog) != 0) _exit(2);
    desc = data_desc(~0u, &word);
    if (int80(NR32_SET_THREAD_AREA, low(&desc), 0, 0) != -38) _exit(1);
}

static void stray_instructions(void) {
    int s = child_signal(non_canonical_handler, 0);
    check(s == SIGSEGV, "non_canonical_handler_faults", s);
    check(child_signal(int_vector, 0x81) == SIGSEGV, "int_0x81_faults", 0);
    check(child_signal(int_vector, 14) == SIGSEGV, "int_14_faults", 0);
    check(child_signal(int_vector, 32) == SIGSEGV, "int_32_faults", 0);
    s = child_signal(do_sysenter, 0);
    check(s == SIGSEGV || s == SIGILL, "sysenter_faults", s);
    s = child_signal(compat_syscall, 0);
    check(s == 0 || s == SIGILL, "syscall_in_compat_mode_is_refused", s);
    s = child_signal(seccomp_int80, 0);
    check(s == 0, "filtered_process_gets_no_int80", s);
}

int main(void) {
    suite = "c32sec";
    sweep_ldt(0x11);
    sweep_ldt(1);
    sweep_tls();
    bad_requests();
    kernel_selectors();
    forged_contexts();
    stray_instructions();
    check(1, "done", 0);
    return 0;
}
