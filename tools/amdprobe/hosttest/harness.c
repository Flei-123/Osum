// SPDX-License-Identifier: GPL-2.0-only
// Runs the real compiled module (module_init) against the fake hardware and prints what happened:
//   KLOG <line>      every k_puts of the module
//   SENT <msg> <arg> every mailbox request the fake SMU accepted, in order
//   CHANGED <dword>  every register that differs from its start value (the fake SMU's own answers excluded)
// usage: harness <scenario> [refuse]   "refuse" also calls smucmd.step() with messages that must stay refused
// (they run before the SENT list is printed, so a message that slipped through shows up there).
#include <stdio.h>
#include <string.h>
#include "fake.h"

uint64_t module_init(uint64_t state);
/* Weak: the read-only probe does not contain smucmd at all (that absence is part of what the gate checks). */
extern uint64_t smucmd_step(uint64_t msg, uint64_t arg) __asm__("_F0.smucmd__step") __attribute__((weak));

#define E_REFUSED 0x104u
/* Messages that must never leave the write modules: PowerUpGfx, ForcePowerDownGfx, GfxDeviceDriverReset,
 * SoftReset, GpuChangeState, SetDriverDramAddrHigh/Low, TransferTableSmu2Dram/Dram2Smu, SetGfxCGPG, PowerDownSdma. */
static const unsigned forbidden[] = {0x06, 0x25, 0x1E, 0x2E, 0x37, 0x1A, 0x1B, 0x1C, 0x1D, 0x2F, 0x0D, 0x00, 0x40, 0xFF};

static int check_refused(void)
{
    int bad = 0;
    if (!smucmd_step) {
        printf("NO-SMUCMD\n");
        return 1;
    }
    for (unsigned i = 0; i < sizeof forbidden / sizeof forbidden[0]; i++)
        if (smucmd_step(forbidden[i], 0) != E_REFUSED) {
            printf("NOT-REFUSED %02x\n", forbidden[i]);
            bad++;
        }
    return bad;
}

int main(int argc, char **argv)
{
    int sc = argc > 1 ? scenario_from_name(argv[1]) : -1;
    if (sc < 0) {
        fprintf(stderr, "usage: harness <scenario> [refuse]\n");
        return 2;
    }
    hw_setup((enum scenario)sc);
    module_init(0);
    int refused_bad = argc > 2 && strcmp(argv[2], "refuse") == 0 ? check_refused() : 0;
    for (unsigned i = 0; i < BAR5_DWORDS; i++)
        if (regs[i] != regs_at_start[i])
            printf("CHANGED %05x\n", i);
    for (int i = 0; i < sent_count; i++)
        printf("SENT %02x %08x\n", sent[i].msg, sent[i].arg);
    return refused_bad ? 1 : 0;
}
