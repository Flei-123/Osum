// SPDX-License-Identifier: GPL-2.0-only
// SMU12 mailbox state machine, stepped from every k_clock_ns() call (the modules poll the clock while they
// wait). A request is a response register that dropped to 0 (or a changed message/argument) since the last
// step. Message ids and replies follow smu_v12_0_ppsmc.h; the clock values are synthetic.
#include <string.h>
#include "fake.h"

struct sent_msg sent[64];
int sent_count;

#define RSP_OK 0x01u
#define RSP_PREREQ 0xFDu
#define RSP_UNKNOWN 0xFEu
#define RSP_FAILED 0xFFu
#define REPLY_DELAY_STEPS 3
#define MIN_MHZ 400u
#define MAX_MHZ 2000u
#define SMU_VERSION 0x00375400u
#define IF_VERSION 14u
#define FCLK_MHZ 1600u
#define GFXOFF_NOT_IN (2u << 1)

static uint32_t seen_msg, seen_arg, seen_rsp;
static uint32_t pending_rsp, pending_arg;
static int pending_delay = -1;
static uint32_t gfxclk = MAX_MHZ;

static uint32_t is_set(uint32_t msg)
{
    return msg == 0x30 || msg == 0x31;
}

static uint32_t reply_for(uint32_t msg, uint32_t arg, uint32_t *rsp)
{
    *rsp = RSP_OK;
    if (scenario == SC_REJECT && msg != 0x02 && msg != 0x03 && !(msg >= 0x2A && msg <= 0x2D) && msg != 0x01) {
        *rsp = RSP_PREREQ;
        return arg;
    }
    if (scenario == SC_FAIL && is_set(msg)) {
        *rsp = RSP_FAILED;
        return arg;
    }
    switch (msg) {
    case 0x01: return arg + 1;
    case 0x02: return SMU_VERSION;
    case 0x03: return IF_VERSION;
    case 0x2A: return gfxclk;
    case 0x2B: return FCLK_MHZ;
    case 0x2C: return scenario == SC_BADCLK ? 0 : MIN_MHZ;
    case 0x2D: return MAX_MHZ;
    case 0x30:
        if (scenario != SC_NOEFFECT && arg < gfxclk)
            gfxclk = arg;
        return arg;
    case 0x07: case 0x0B: case 0x0C: case 0x31: case 0x3B: case 0x3C:
        return arg;
    case 0x08:
        if (scenario != SC_GFXON_STUCK)
            regs[REG_GFXOFF] = GFXOFF_NOT_IN;
        return arg;
    default:
        *rsp = RSP_UNKNOWN;
        return arg;
    }
}

static void accept(uint32_t msg, uint32_t arg)
{
    if (sent_count < 64) {
        sent[sent_count].msg = msg;
        sent[sent_count].arg = arg;
        sent_count++;
    }
    if (scenario == SC_TIMEOUT)
        return;
    pending_arg = reply_for(msg, arg, &pending_rsp);
    pending_delay = REPLY_DELAY_STEPS;
}

void smu_step(void)
{
    if (pending_delay > 0 && --pending_delay == 0) {
        regs[REG_ARG] = pending_arg;
        regs[REG_RSP] = pending_rsp;
        pending_delay = -1;
    }
    int is_request = regs[REG_RSP] == 0 && pending_delay < 0 &&
        (seen_rsp != 0 || regs[REG_MSG] != seen_msg || regs[REG_ARG] != seen_arg);
    if (is_request && regs[REG_MSG] != 0 && regs[REG_MSG] != 0xFFFFFFFFu)
        accept(regs[REG_MSG], regs[REG_ARG]);
    seen_msg = regs[REG_MSG];
    seen_arg = regs[REG_ARG];
    seen_rsp = regs[REG_RSP];
}

/* Called once the start values of the registers are in place: they are state, not requests. */
void smu_reset(void)
{
    seen_msg = regs[REG_MSG];
    seen_arg = regs[REG_ARG];
    seen_rsp = regs[REG_RSP];
    pending_delay = -1;
    sent_count = 0;
    gfxclk = MAX_MHZ;
}
