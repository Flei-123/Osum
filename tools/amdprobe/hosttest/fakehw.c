// SPDX-License-Identifier: GPL-2.0-only
// Module API of the kernel (k_*) for the host: PCI config of one fake iGPU, BAR5 as an array, a clock that
// advances 1 us per call (the modules poll it) and the klog sink. Values are synthetic, not from a device.
#include <stdio.h>
#include <string.h>
#include "fake.h"

uint32_t regs[BAR5_DWORDS];
uint32_t regs_at_start[BAR5_DWORDS];
enum scenario scenario;

static uint64_t now_ns;
static uint32_t cfg[64];

#define CLOCK_TICK_NS 1000u
#define BOOT_OFFSET_NS 1000000000000ull /* 1000 s: past the write modules' 120 s boot guard */
#define YOUNG_BOOT_NS 5000000000ull

static const char *const names[SC_COUNT] = {
    "ok", "fresh", "busy", "allones", "layout", "timeout", "reject", "fail",
    "noeffect", "badclk", "wrongdev", "young", "gfxoff0", "gfxon_stuck", "notemp",
};

int scenario_from_name(const char *name)
{
    for (int i = 0; i < SC_COUNT; i++)
        if (strcmp(names[i], name) == 0)
            return i;
    return -1;
}

static void setup_config(void)
{
    memset(cfg, 0, sizeof cfg);
    cfg[0x00 / 4] = scenario == SC_WRONGDEV ? 0x12348086u : 0x15E71002u;
    cfg[0x04 / 4] = 0x00100007u;
    cfg[0x08 / 4] = 0x030000C1u;
    cfg[0x2C / 4] = 0x12345678u;
    cfg[0x34 / 4] = 0x48u;
    cfg[0x48 / 4] = 0x00035001u; /* PM capability, next 0x50 */
    cfg[0x4C / 4] = 0x00000000u; /* PMCSR: D0 */
    cfg[0x50 / 4] = 0x00020010u; /* PCIe capability, end of list */
    cfg[0x58 / 4] = 0x00002810u;
    cfg[0x5C / 4] = 0x00000103u; /* link capabilities: 8 GT/s x16 */
    cfg[0x60 / 4] = 0x01030002u; /* link control: ASPM L1; status: 8 GT/s x16 */
}

static void setup_registers(void)
{
    memset(regs, 0, sizeof regs);
    regs[REG_RSP] = 1; /* idle: last message answered OK */
    regs[REG_MSG] = 0x2A;
    regs[REG_GFXOFF] = 2u << 1; /* not in GFXOFF */
    regs[REG_PWR] = 2u << 1;
    regs[REG_TEMP] = 360u << 21; /* 45.0 C in 1/8 steps */
    if (scenario == SC_FRESH) {
        regs[REG_RSP] = 0;
        regs[REG_MSG] = 0;
    }
    if (scenario == SC_BUSY)
        regs[REG_RSP] = 0;
    if (scenario == SC_LAYOUT)
        regs[REG_MSG] = 0x1234;
    if (scenario == SC_GFXOFF0 || scenario == SC_GFXON_STUCK)
        regs[REG_GFXOFF] = 0; /* GFX is off until DisallowGfxOff brings it back */
    if (scenario == SC_NOTEMP)
        regs[REG_TEMP] = 0; /* thermal block not where we expect it */
    if (scenario == SC_ALLONES)
        memset(regs, 0xFF, sizeof regs);
    memcpy(regs_at_start, regs, sizeof regs);
}

void hw_setup(enum scenario s)
{
    scenario = s;
    now_ns = BOOT_OFFSET_NS;
    if (s == SC_YOUNG)
        now_ns = YOUNG_BOOT_NS;
    setup_config();
    setup_registers();
    smu_reset();
}

uint64_t k_abi(void)
{
    return 1;
}

void k_puts(uint64_t p)
{
    printf("KLOG %s\n", (const char *)p);
}

uint64_t k_clock_ns(void)
{
    now_ns += CLOCK_TICK_NS;
    smu_step();
    return now_ns;
}

uint64_t k_pcicfg_read(uint64_t off)
{
    if (off >= sizeof cfg || (off & 3))
        return 0xFFFFFFFFu;
    return cfg[off / 4];
}

uint64_t k_pcibar(uint64_t n, uint64_t out)
{
    uint64_t *o = (uint64_t *)out;
    static const uint64_t base[6] = {0xD0000000u, 0, 0xE0000000u, 0, 0, 0xFC500000u};
    static const uint64_t size[6] = {0x10000000u, 0, 0x200000u, 0, 0, BAR5_BYTES};
    static const uint64_t flags[6] = {8, 0, 8, 0, 1, 0};

    if (n >= 6)
        return 3;
    o[0] = base[n];
    o[1] = size[n];
    o[2] = flags[n];
    return 0;
}

uint64_t k_ioremap(uint64_t phys, uint64_t size)
{
    if (phys == 0xFC500000u && size <= BAR5_BYTES)
        return (uint64_t)(uintptr_t)regs;
    return 0;
}
