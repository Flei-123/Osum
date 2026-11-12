#define TNAME "ptrace2"
#include "t.h"
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/ptrace.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <sys/user.h>
#include <sys/wait.h>
#include <time.h>
#include <elf.h>
#include <fcntl.h>

#ifndef PTRACE_SEIZE
#define PTRACE_SEIZE 0x4206
#define PTRACE_INTERRUPT 0x4207
#define PTRACE_LISTEN 0x4208
#endif
#ifndef PTRACE_EVENT_STOP
#define PTRACE_EVENT_STOP 128
#endif
#ifndef PTRACE_O_EXITKILL
#define PTRACE_O_EXITKILL 0x100000
#endif
#ifndef NT_PRFPREG
#define NT_PRFPREG 2
#endif

#define SI_KERNEL_CODE 0x80
#define TRAP_TRACE_CODE 2
#define XMM5_OFFSET 240
#define PATTERN_A 0x1122334455667788UL
#define PATTERN_B 0x8877665544332211UL

static volatile long marker;

static int wait_status(pid_t pid)
{
    int st = 0;
    waitpid(pid, &st, __WALL);
    return st;
}

static int event_of(int st)
{
    return (st >> 16) & 0xff;
}

static pid_t spawn_spinner(void)
{
    pid_t pid = fork();
    if (pid == 0) {
        for (;;)
            pause();
    }
    return pid;
}

static void reap_killed(pid_t pid)
{
    kill(pid, SIGKILL);
    int st = 0;
    for (int i = 0; i < 50; i++) {
        pid_t got = waitpid(pid, &st, __WALL | WNOHANG);
        if (got == pid && (WIFSIGNALED(st) || WIFEXITED(st)))
            return;
        if (got == pid)
            ptrace(PTRACE_CONT, pid, 0, (void *)(long)SIGKILL);
        usleep(20000);
    }
}

static void check_options(void)
{
    pid_t pid = spawn_spinner();
    errno = 0;
    long r = ptrace(PTRACE_SEIZE, pid, 0, (void *)0x40000000L);
    CHECK("seize_bad_options", r == -1 && errno == EINVAL, "r %ld errno %d", r, errno);
    r = ptrace(PTRACE_SEIZE, pid, 0, (void *)(long)(PTRACE_O_TRACESYSGOOD | PTRACE_O_EXITKILL));
    CHECKC("seize_ok", r == 0);
    kill(pid, SIGSTOP);
    int st = wait_status(pid);
    CHECK("seize_sigstop_delivery_stop", WIFSTOPPED(st) && WSTOPSIG(st) == SIGSTOP && event_of(st) == 0, "st %x", st);
    errno = 0;
    r = ptrace(PTRACE_SETOPTIONS, pid, 0, (void *)0x40000000L);
    CHECK("setoptions_bad", r == -1 && errno == EINVAL, "r %ld errno %d", r, errno);
    reap_killed(pid);
}

static void check_group_stop(void)
{
    pid_t pid = spawn_spinner();
    ptrace(PTRACE_SEIZE, pid, 0, 0);
    kill(pid, SIGSTOP);
    int st = wait_status(pid);
    char info[128];
    memset(info, 0, sizeof info);
    long r = ptrace(PTRACE_GETSIGINFO, pid, 0, info);
    CHECK("gs_siginfo_signal_stop", r == 0 && *(int *)info == SIGSTOP, "r %ld signo %d st %x", r, *(int *)info, st);
    ptrace(PTRACE_CONT, pid, 0, (void *)(long)SIGSTOP);
    st = wait_status(pid);
    CHECK("gs_event_stop", WIFSTOPPED(st) && event_of(st) == PTRACE_EVENT_STOP && WSTOPSIG(st) == SIGSTOP, "st %x", st);
    errno = 0;
    r = ptrace(PTRACE_GETSIGINFO, pid, 0, info);
    CHECK("gs_siginfo_einval", r == -1 && errno == EINVAL, "r %ld errno %d", r, errno);
    r = ptrace(PTRACE_LISTEN, pid, 0, 0);
    CHECKC("gs_listen", r == 0);
    usleep(100000);
    int quiet = 0;
    pid_t got = waitpid(pid, &st, __WALL | WNOHANG);
    quiet = got == 0;
    CHECK("gs_listen_quiet", quiet, "got %d st %x", (int)got, st);
    r = ptrace(PTRACE_INTERRUPT, pid, 0, 0);
    st = wait_status(pid);
    CHECK("gs_interrupt_wakes_listen", r == 0 && WIFSTOPPED(st) && event_of(st) == PTRACE_EVENT_STOP && WSTOPSIG(st) == SIGTRAP, "r %ld st %x", r, st);
    ptrace(PTRACE_CONT, pid, 0, 0);
    kill(pid, SIGSTOP);
    st = wait_status(pid);
    ptrace(PTRACE_CONT, pid, 0, (void *)(long)SIGSTOP);
    st = wait_status(pid);
    ptrace(PTRACE_LISTEN, pid, 0, 0);
    kill(pid, SIGCONT);
    st = wait_status(pid);
    CHECK("gs_sigcont_wakes_listen", WIFSTOPPED(st) && event_of(st) == PTRACE_EVENT_STOP && WSTOPSIG(st) == SIGTRAP, "st %x", st);
    ptrace(PTRACE_CONT, pid, 0, 0);
    st = wait_status(pid);
    int cont_seen = WIFSTOPPED(st) && WSTOPSIG(st) == SIGCONT;
    if (cont_seen)
        ptrace(PTRACE_CONT, pid, 0, (void *)(long)SIGCONT);
    usleep(50000);
    CHECK("gs_runs_after_cont", kill(pid, 0) == 0, "errno %d", errno);
    reap_killed(pid);
}

static int alive_after(pid_t pid, int millis)
{
    for (int i = 0; i < millis / 20; i++) {
        if (kill(pid, 0) != 0)
            return 0;
        usleep(20000);
    }
    return 1;
}

static void check_exitkill(void)
{
    int fds[2];
    pipe(fds);
    pid_t mid = fork();
    if (mid == 0) {
        pid_t killed = spawn_spinner();
        pid_t kept = spawn_spinner();
        ptrace(PTRACE_SEIZE, killed, 0, (void *)(long)PTRACE_O_EXITKILL);
        ptrace(PTRACE_SEIZE, kept, 0, 0);
        pid_t both[2] = { killed, kept };
        (void)!write(fds[1], both, sizeof both);
        _exit(0);
    }
    pid_t both[2] = { 0, 0 };
    ssize_t n = read(fds[0], both, sizeof both);
    int st = 0;
    waitpid(mid, &st, 0);
    CHECK("exitkill_setup", n == (ssize_t)sizeof both && both[0] > 0 && both[1] > 0, "n %ld", (long)n);
    int dead = !alive_after(both[0], 2000);
    CHECK("exitkill_kills_tracee", dead, "pid %d still alive", (int)both[0]);
    CHECK("exitkill_control_survives", alive_after(both[1], 300), "pid %d died", (int)both[1]);
    kill(both[0], SIGKILL);
    kill(both[1], SIGKILL);
}

static void body_fp(void)
{
    uint64_t seen = 0;
    uint64_t pid = (uint64_t)getpid();
    uint64_t nr = SYS_kill;
    __asm__ volatile("movq %[pat], %%xmm5\n\tsyscall\n\tmovq %%xmm5, %[out]"
                     : [out] "=r"(seen), "+a"(nr)
                     : [pat] "r"(PATTERN_A), "D"(pid), "S"((uint64_t)SIGSTOP)
                     : "rcx", "r11", "xmm5", "memory");
    _exit(seen == PATTERN_B ? 11 : 12);
}

static void check_fpregs(void)
{
    pid_t pid = fork();
    if (pid == 0) {
        ptrace(PTRACE_TRACEME, 0, 0, 0);
        body_fp();
    }
    int st = wait_status(pid);
    unsigned char fp[512];
    memset(fp, 0, sizeof fp);
    struct iovec iov = { fp, sizeof fp };
    long r = ptrace(PTRACE_GETREGSET, pid, (void *)NT_PRFPREG, &iov);
    uint64_t seen = 0;
    memcpy(&seen, fp + XMM5_OFFSET, 8);
    CHECKC("fp_getregset", r == 0 && iov.iov_len == sizeof fp);
    CHECK("fp_xmm5_value", seen == PATTERN_A, "xmm5 %lx st %x", (unsigned long)seen, st);
    unsigned char fp2[512];
    memset(fp2, 0, sizeof fp2);
    r = ptrace(PTRACE_GETFPREGS, pid, 0, fp2);
    CHECK("fp_getfpregs_same", r == 0 && memcmp(fp, fp2, sizeof fp) == 0, "r %ld", r);
    uint64_t put = PATTERN_B;
    memcpy(fp + XMM5_OFFSET, &put, 8);
    uint32_t bad_mxcsr = 0xFFFFFFFF;
    memcpy(fp + 24, &bad_mxcsr, 4);
    iov.iov_len = sizeof fp;
    r = ptrace(PTRACE_SETREGSET, pid, (void *)NT_PRFPREG, &iov);
    CHECKC("fp_setregset", r == 0);
    ptrace(PTRACE_CONT, pid, 0, 0);
    st = wait_status(pid);
    CHECK("fp_write_visible", WIFEXITED(st) && WEXITSTATUS(st) == 11, "st %x", st);
}

static void __attribute__((noinline)) bp_target(void)
{
    marker = marker + 1;
}

static void body_breakpoint(void)
{
    ptrace(PTRACE_TRACEME, 0, 0, 0);
    raise(SIGSTOP);
    bp_target();
    _exit(9);
}

static void check_int3(void)
{
    pid_t pid = fork();
    if (pid == 0)
        body_breakpoint();
    int st = wait_status(pid);
    unsigned long addr = (unsigned long)bp_target;
    errno = 0;
    unsigned long orig = (unsigned long)ptrace(PTRACE_PEEKTEXT, pid, (void *)addr, 0);
    unsigned long patched = (orig & ~0xffUL) | 0xCC;
    long r = ptrace(PTRACE_POKETEXT, pid, (void *)addr, (void *)patched);
    CHECKC("bp_poke_int3", r == 0 && errno == 0);
    ptrace(PTRACE_CONT, pid, 0, 0);
    st = wait_status(pid);
    CHECK("bp_sigtrap", WIFSTOPPED(st) && WSTOPSIG(st) == SIGTRAP, "st %x", st);
    struct user_regs_struct regs;
    ptrace(PTRACE_GETREGS, pid, 0, &regs);
    CHECK("bp_rip_after_int3", regs.rip == addr + 1, "rip %lx addr %lx", (unsigned long)regs.rip, addr);
    int info[32];
    memset(info, 0, sizeof info);
    r = ptrace(PTRACE_GETSIGINFO, pid, 0, info);
    CHECK("bp_siginfo_kernel", r == 0 && info[0] == SIGTRAP && info[2] == SI_KERNEL_CODE, "r %ld signo %d code %x", r, info[0], info[2]);
    ptrace(PTRACE_POKETEXT, pid, (void *)addr, (void *)orig);
    regs.rip = addr;
    ptrace(PTRACE_SETREGS, pid, 0, &regs);
    ptrace(PTRACE_SINGLESTEP, pid, 0, 0);
    st = wait_status(pid);
    memset(info, 0, sizeof info);
    r = ptrace(PTRACE_GETSIGINFO, pid, 0, info);
    CHECK("bp_step_siginfo_trace", WIFSTOPPED(st) && r == 0 && info[0] == SIGTRAP && info[2] == TRAP_TRACE_CODE, "st %x code %x", st, info[2]);
    ptrace(PTRACE_CONT, pid, 0, 0);
    st = wait_status(pid);
    CHECK("bp_resume_exit", WIFEXITED(st) && WEXITSTATUS(st) == 9, "st %x", st);
}

static void check_event_siginfo(void)
{
    pid_t pid = fork();
    if (pid == 0) {
        ptrace(PTRACE_TRACEME, 0, 0, 0);
        raise(SIGSTOP);
        _exit(4);
    }
    int st = wait_status(pid);
    ptrace(PTRACE_SETOPTIONS, pid, 0, (void *)(long)PTRACE_O_TRACEEXIT);
    ptrace(PTRACE_CONT, pid, 0, 0);
    st = wait_status(pid);
    int info[32];
    memset(info, 0, sizeof info);
    long r = ptrace(PTRACE_GETSIGINFO, pid, 0, info);
    CHECK("event_siginfo_code", r == 0 && event_of(st) == PTRACE_EVENT_EXIT && info[2] == ((PTRACE_EVENT_EXIT << 8) | SIGTRAP), "r %ld st %x code %x", r, st, info[2]);
    ptrace(PTRACE_CONT, pid, 0, 0);
    wait_status(pid);
}

static void check_proc_mem(void)
{
    marker = 0x2468;
    pid_t pid = fork();
    if (pid == 0)
        body_breakpoint();
    wait_status(pid);
    char path[48];
    snprintf(path, sizeof path, "/proc/%d/mem", (int)pid);
    int fd = open(path, O_RDWR);
    CHECKC("mem_open", fd >= 0);
    long word = 0;
    ssize_t n = pread(fd, &word, sizeof word, (off_t)(uintptr_t)&marker);
    CHECK("mem_read", n == (ssize_t)sizeof word && word == 0x2468, "n %ld word %lx", (long)n, word);
    long put = 0x1357;
    n = pwrite(fd, &put, sizeof put, (off_t)(uintptr_t)&marker);
    errno = 0;
    long seen = ptrace(PTRACE_PEEKDATA, pid, (void *)&marker, 0);
    CHECK("mem_write_visible", n == (ssize_t)sizeof put && seen == 0x1357, "n %ld seen %lx", (long)n, seen);
    CHECK("mem_write_private", marker == 0x2468, "tracer marker %lx", marker);
    unsigned char probe = 0;
    n = pread(fd, &probe, 1, 0);
    CHECK("mem_unmapped_fails", n <= 0, "n %ld", (long)n);
    unsigned char orig = 0;
    pread(fd, &orig, 1, (off_t)(uintptr_t)bp_target);
    unsigned char brk = 0xCC;
    n = pwrite(fd, &brk, 1, (off_t)(uintptr_t)bp_target);
    unsigned char back = 0;
    pread(fd, &back, 1, (off_t)(uintptr_t)bp_target);
    CHECK("mem_write_text", n == 1 && back == 0xCC, "n %ld back %x", (long)n, back);
    pwrite(fd, &orig, 1, (off_t)(uintptr_t)bp_target);
    close(fd);
    ptrace(PTRACE_CONT, pid, 0, 0);
    int st = wait_status(pid);
    CHECK("mem_child_exit", WIFEXITED(st) && WEXITSTATUS(st) == 9, "st %x", st);
}

int main(void)
{
    alarm(90);
    check_options();
    check_group_stop();
    check_exitkill();
    check_fpregs();
    check_int3();
    check_event_siginfo();
    check_proc_mem();
    return 0;
}
