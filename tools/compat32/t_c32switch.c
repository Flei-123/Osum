// SPDX-License-Identifier: GPL-2.0-only
// The segment state follows its task: preemption, threads, a shared LDT, fork and execve.
#include <pthread.h>
#include "compat32.h"

#define THREADS 4
#define ROUNDS 40000000u

static struct c32 ctxs[THREADS];
static struct desc descs[THREADS], desc;
static uint32_t values[THREADS];

// Each thread keeps its own base behind the same selector while the others preempt it.
static void *tls_thread(void *arg) {
    long i = (long)arg;
    values[i] = 0x1000 + i;
    descs[i] = data_desc(12, &values[i]);
    if (int80(NR32_SET_THREAD_AREA, low(&descs[i]), 0, 0) != 0) return 0;
    load_gs(12 * 8 + 3);
    ctxs[i].arg0 = values[i];
    ctxs[i].arg1 = ROUNDS;
    return (void *)(long)run32(&ctxs[i], c32_check_gs);
}

static void preemption(void) {
    pthread_t t[THREADS];
    for (long i = 0; i < THREADS; i++) pthread_create(&t[i], 0, tls_thread, (void *)i);
    int good = 0;
    for (int i = 0; i < THREADS; i++) {
        void *r = 0;
        pthread_join(t[i], &r);
        good += r != 0;
    }
    check(good == THREADS, "tls_survives_preemption", good);
}

static uint32_t shared = 0x7777, inherited = 0x4242;
static volatile int ldt_ready;

static void *ldt_thread(void *arg) {
    while (!ldt_ready) __asm__ volatile("pause");
    load_gs(3 * 8 + 7);
    return (void *)(long)gs_word();
}

static void shared_ldt(void) {
    pthread_t t;
    void *seen = 0;
    pthread_create(&t, 0, ldt_thread, 0);
    usleep(50000);
    desc = data_desc(3, &shared);
    long r = modify_ldt(0x11, &desc, sizeof desc);
    ldt_ready = 1;
    pthread_join(t, &seen);
    check(r == 0 && (long)seen == shared, "thread_sees_new_ldt_entry", (long)seen);
}

static void *gs_of_new_thread(void *arg) {
    return (void *)(long)((read_gs_sel() << 16) | (gs_word() & 0xffff));
}

static void clone_inherits(void) {
    desc = data_desc(12, &inherited);
    int80(NR32_SET_THREAD_AREA, low(&desc), 0, 0);
    load_gs(12 * 8 + 3);
    pthread_t t;
    void *r = 0;
    pthread_create(&t, 0, gs_of_new_thread, 0);
    pthread_join(t, &r);
    check((long)r == (((12 * 8 + 3) << 16) | inherited), "thread_inherits_tls", (long)r);
}

static void *own_self(void *arg) { return (void *)pthread_self(); }

// CLONE_SETTLS must win over an FS selector the creating thread has loaded.
static void settls_beats_selector(void) {
    static unsigned long base;
    syscall(SYS_arch_prctl, ARCH_GET_FS, &base);
    desc = data_desc(13, (void *)base);
    long r = int80(NR32_SET_THREAD_AREA, low(&desc), 0, 0);
    __asm__ volatile("mov %0, %%fs" ::"r"((uint16_t)(13 * 8 + 3)));
    pthread_t t;
    void *self = 0;
    pthread_create(&t, 0, own_self, 0);
    pthread_join(t, &self);
    syscall(SYS_arch_prctl, ARCH_SET_FS, base);
    check(base < 0x100000000ul && r == 0 && self == (void *)t, "new_thread_has_own_fs", r);
}

static uint32_t child_value = 0x9999;

static void in_child(long parent_value) {
    if (gs_word() != inherited) _exit(1);
    load_gs(3 * 8 + 7);
    if (gs_word() != shared) _exit(2);
    desc = data_desc(3, &child_value);
    if (modify_ldt(0x11, &desc, sizeof desc) != 0 || gs_word() != child_value) _exit(3);
}

static void fork_copies(void) {
    load_gs(12 * 8 + 3);
    int s = child_signal(in_child, 0);
    check(s == 0, "fork_child_has_selectors_and_ldt", s);
    check(gs_word() == inherited, "parent_tls_unchanged", gs_word());
    load_gs(3 * 8 + 7);
    check(gs_word() == shared, "child_ldt_write_is_private", gs_word());
}

static void exec_self(long unused) {
    load_gs(12 * 8 + 3);
    execl("/bin/t_c32switch", "t_c32switch", "after-exec", (char *)0);
    _exit(1);
}

static int after_exec(void) {
    uint64_t one = 0;
    if (read_gs_sel() != 0) return 2;
    if (modify_ldt(0, &one, sizeof one) != 0) return 3;
    return lar(12 * 8 + 3) == 0 ? 0 : 4;
}

// A plain 64-bit GS base next to compat tasks on the same CPUs.
static void gs_base_survives(void) {
    static unsigned long word = 0x123456;
    load_gs(0);
    syscall(SYS_arch_prctl, ARCH_SET_GS, &word);
    int good = 1;
    for (int i = 0; i < 200; i++) {
        usleep(1000);
        good &= gs_word() == 0x123456;
    }
    check(good, "gs_base_survives_switches", gs_word());
}

static void *tls_noise(void *arg) { return tls_thread(arg); }

int main(int argc, char **argv) {
    suite = "c32switch";
    if (argc > 1) return after_exec();
    preemption();
    shared_ldt();
    clone_inherits();
    settls_beats_selector();
    fork_copies();
    int s = child_signal(exec_self, 0);
    check(s == 0, "execve_clears_selectors_tls_ldt", s);
    pthread_t noise;
    pthread_create(&noise, 0, tls_noise, (void *)1);
    gs_base_survives();
    pthread_join(noise, 0);
    check(1, "done", 0);
    return 0;
}
