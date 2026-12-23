// SPDX-License-Identifier: GPL-2.0-only
// Signals that interrupt 32-bit code: the handler runs in 64-bit mode, sees the interrupted CS and
// may change it (the way Wine switches), and sigreturn restores compat mode.
#include <sys/time.h>
#include "compat32.h"

static struct c32 ctx;
static struct desc desc;
static uint32_t tls = 0xabcd;
static volatile uint32_t flag, seen_cs, seen_ss, handler_cs, handler_df;

static void on_alarm(int sig, siginfo_t *si, void *ucv) {
    ucontext_t *uc = ucv;
    uint64_t segs = uc->uc_mcontext.gregs[REG_CSGSFS];
    uint32_t cs, flags;
    __asm__ volatile("mov %%cs, %0" : "=r"(cs));
    __asm__ volatile("pushfq; popq %%rax" : "=a"(flags));
    seen_cs = segs & 0xffff;
    seen_ss = segs >> 48;
    handler_cs = cs;
    handler_df = flags & 0x400;
    flag = 1;
}

// Leaves the endless 32-bit loop by redirecting the interrupted context to 64-bit code.
static void redirect(int sig, siginfo_t *si, void *ucv) {
    ucontext_t *uc = ucv;
    uint64_t segs = uc->uc_mcontext.gregs[REG_CSGSFS];
    uc->uc_mcontext.gregs[REG_CSGSFS] = (segs & ~0xffffull) | USER64_CS;
    uc->uc_mcontext.gregs[REG_RIP] = (uintptr_t)ret64;
}

static void arm(void (*handler)(int, siginfo_t *, void *)) {
    struct sigaction sa = {0};
    sa.sa_sigaction = handler;
    sa.sa_flags = SA_SIGINFO;
    sigaction(SIGALRM, &sa, 0);
    struct itimerval it = {{0, 0}, {0, 30000}};
    setitimer(ITIMER_REAL, &it, 0);
}

int main(void) {
    suite = "c32signal";
    desc = data_desc(~0u, &tls);
    int80(NR32_SET_THREAD_AREA, low(&desc), 0, 0);
    load_gs(12 * 8 + 3);

    ctx.arg0 = low((void *)&flag);
    arm(on_alarm);
    run32(&ctx, c32_wait_flag);
    check(seen_cs == USER32_CS && seen_ss == USER_DS, "context_names_compat_cs", seen_cs);
    check(handler_cs == USER64_CS, "handler_runs_in_64bit", handler_cs);
    check(handler_df == 0, "handler_has_df_clear", handler_df);
    check(ctx.res2 == USER32_CS, "sigreturn_returns_to_compat", ctx.res2);
    check(ctx.res == tls && read_gs_sel() == 12 * 8 + 3, "tls_intact_after_signal", ctx.res);

    arm(redirect);
    ctx.res = 0;
    run32(&ctx, c32_spin);
    check(1, "handler_switches_to_64bit", 0);

    // Many signals into a running compat loop.
    struct sigaction sa = {0};
    sa.sa_sigaction = on_alarm;
    sa.sa_flags = SA_SIGINFO;
    sigaction(SIGALRM, &sa, 0);
    struct itimerval fast = {{0, 2000}, {0, 2000}}, off = {{0, 0}, {0, 0}};
    setitimer(ITIMER_REAL, &fast, 0);
    ctx.arg0 = tls;
    ctx.arg1 = 100000000u;
    uint32_t good = run32(&ctx, c32_check_gs);
    setitimer(ITIMER_REAL, &off, 0);
    check(good == 1, "compat_loop_under_signals", good);
    check(1, "done", 0);
    return 0;
}
