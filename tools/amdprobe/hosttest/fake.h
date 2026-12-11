/* SPDX-License-Identifier: GPL-2.0-only */
/* Fake hardware for running the amdprobe/amdpwr modules on the build host: the module API (k_*), a PCI
 * function, the register BAR as plain memory and a small SMU12 mailbox state machine. */
#ifndef AMDPROBE_FAKE_H
#define AMDPROBE_FAKE_H

#include <stdint.h>

#define BAR5_BYTES 0x80000u
#define BAR5_DWORDS (BAR5_BYTES / 4)

/* Dword indexes: the same registers as module/store/amdlib/smuregs.fi, restated on purpose so a typo there is caught. */
#define REG_MSG 0x16282u
#define REG_ARG 0x16292u
#define REG_RSP 0x1629Au
#define REG_DC_MSG 0x16283u
#define REG_GFXOFF 0x168C8u
#define REG_PWR 0x16B83u
#define REG_TEMP 0x16600u

enum scenario {
    SC_OK, SC_FRESH, SC_BUSY, SC_ALLONES, SC_LAYOUT, SC_TIMEOUT, SC_REJECT, SC_FAIL,
    SC_NOEFFECT, SC_BADCLK, SC_WRONGDEV, SC_YOUNG, SC_GFXOFF0, SC_GFXON_STUCK, SC_NOTEMP, SC_COUNT
};

struct sent_msg {
    uint32_t msg;
    uint32_t arg;
};

extern uint32_t regs[BAR5_DWORDS];
extern uint32_t regs_at_start[BAR5_DWORDS];
extern struct sent_msg sent[64];
extern int sent_count;
extern enum scenario scenario;

void hw_setup(enum scenario s);
void smu_step(void);
void smu_reset(void);
int scenario_from_name(const char *name);

#endif
