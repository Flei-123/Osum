// SPDX-License-Identifier: GPL-2.0-only
// Compat mode works: far transfer, set_thread_area, modify_ldt, int $0x80.
#include "compat32.h"

static struct c32 ctx;
static struct desc desc;
static uint32_t tls_a = 0x11223344, tls_b = 0x55667788;
static uint16_t tls_sel;

static void tls_slots(void) {
    desc = data_desc(~0u, &tls_a);
    long r = int80(NR32_SET_THREAD_AREA, low(&desc), 0, 0);
    check(r == 0 && desc.entry_number == 12, "set_thread_area_picks_12", r);
    tls_sel = desc.entry_number * 8 + 3;
    load_gs(tls_sel);
    check(gs_word() == tls_a, "gs_reads_tls_in_64bit", gs_word());
    check(run32(&ctx, c32_read_gs) == tls_a, "gs_reads_tls_in_32bit", ctx.res);

    memset(&desc, 0, sizeof desc);
    desc.entry_number = 12;
    r = int80(NR32_GET_THREAD_AREA, low(&desc), 0, 0);
    check(r == 0 && desc.base_addr == low(&tls_a) && desc.limit == 0xfffff, "get_thread_area_reads_back", r);

    desc = data_desc(13, &tls_b);
    r = int80(NR32_SET_THREAD_AREA, low(&desc), 0, 0);
    load_gs(13 * 8 + 3);
    check(r == 0 && gs_word() == tls_b, "second_tls_slot", r);
    load_gs(tls_sel);
}

static void int80_from_32bit(void) {
    desc = data_desc(14, &tls_b);
    ctx.res2 = NR32_SET_THREAD_AREA;
    ctx.arg0 = low(&desc);
    check(run32(&ctx, c32_int80) == 0, "int80_from_32bit", (int)ctx.res);
    ctx.res2 = 20; // getpid: not in the table yet
    check((int)run32(&ctx, c32_int80) == -38, "unknown_int80_is_enosys", (int)ctx.res);
    check((int)run32(&ctx, c32_int80) == -38, "unknown_int80_again", (int)ctx.res);
}

static uint64_t ldt_copy[4];

static void ldt(void) {
    check(modify_ldt(0, ldt_copy, sizeof ldt_copy) == 0, "no_ldt_at_first", 0);
    desc = data_desc(1, &tls_b);
    long r = modify_ldt(0x11, &desc, sizeof desc);
    check(r == 0, "modify_ldt_data", r);
    load_gs(1 * 8 + 7);
    check(gs_word() == tls_b, "gs_reads_ldt_entry", gs_word());
    check(run32(&ctx, c32_read_gs) == tls_b, "ldt_entry_in_32bit", ctx.res);

    // A 32-bit code segment in the LDT, entered at offset 0.
    struct desc code = {2, low(c32_far_block), 0xfff, F_SEG32 | F_CONTENTS_CODE};
    r = int80(NR32_MODIFY_LDT, 0x11, low(memcpy(&desc, &code, sizeof code)), sizeof code);
    check(r == 0, "modify_ldt_code_via_int80", r);
    ctx.res = 0;
    ctx.entry = 0;
    ctx.cs = 2 * 8 + 7;
    call32(&ctx);
    check(ctx.res == 0x5a5a, "far_call_into_ldt_code", ctx.res);

    r = modify_ldt(0, ldt_copy, sizeof ldt_copy);
    check(r == sizeof ldt_copy && ldt_copy[1] && ldt_copy[2] && !ldt_copy[0], "modify_ldt_read", r);
    load_gs(tls_sel);
}

// musl's TLS goes through FS: load a selector over the same base, so libc keeps working, then let
// arch_prctl take the base back.
static void arch_prctl_drops_selector(void) {
    static unsigned long base;
    static uint32_t probe = 0xcafe;
    syscall(SYS_arch_prctl, ARCH_GET_FS, &base);
    desc = data_desc(12, &probe);
    int80(NR32_SET_THREAD_AREA, low(&desc), 0, 0);
    uint32_t seen;
    uint16_t sel = tls_sel, after;
    long ret;
    register long r10 __asm__("r10") = 0;
    __asm__ volatile("mov %[sel], %%fs\n\t"
                     "movl %%fs:0, %[seen]\n\t"
                     "mov $158, %%eax\n\t"
                     "syscall\n\t"
                     "mov %%fs, %[after]"
                     : [seen] "=&r"(seen), [after] "=&r"(after), "=&a"(ret)
                     : [sel] "r"(sel), "D"((long)ARCH_SET_FS), "S"(base), "r"(r10)
                     : "rcx", "r11", "memory");
    check(seen == probe, "fs_selector_sets_base", seen);
    check(ret == 0 && after == 0, "arch_prctl_clears_selector", after);
}

int main(void) {
    suite = "c32seg";
    check(run32(&ctx, c32_far_block) == 0x5a5a, "far_transfer_and_back", ctx.res);
    tls_slots();
    int80_from_32bit();
    ldt();
    arch_prctl_drops_selector();
    check(1, "done", 0);
    return 0;
}
