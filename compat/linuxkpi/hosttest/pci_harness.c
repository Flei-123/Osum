// SPDX-License-Identifier: GPL-2.0-only
// Host test of the shared PCI runtime (pci_dev.c, pci_power.c, pci_link.c) against a fake config space of one
// Renoir-like function: PM capability, PCIe capability, saved state, D-states, PME, pending transactions, link caps.
#include <linux/pci.h>
#include "hostrt.h"
#include "lkpi_common.h"

#define CFG_BYTES 256
#define CFG_DWORDS (CFG_BYTES / 4)
#define WRITE_LOG_MAX 64
#define CAP_POINTER 0x34
#define CAP_PM 0x48
#define CAP_EXP 0x58
#define PCI_STATUS_CAP_LIST_BIT (0x10U << 16)
#define PM_CTRL (CAP_PM + 4)
#define PM_CAP_PME_D3HOT 0x40000000U
#define EXP_DEVSTA (CAP_EXP + 8)
#define EXP_LNKCAP (CAP_EXP + 12)
#define EXP_LNKCTL (CAP_EXP + 16)
#define DEVSTA_TRPND (0x20U << 16)
/* LNKCAP: max speed code 3 (8 GT/s), max width x16. LNKSTA: speed code 2 (5 GT/s), width x8. */
#define LNKCAP_8GT_X16 (3U | (16U << 4))
#define LNKSTA_5GT_X8 ((2U | (8U << 4)) << 16)
#define LNKCTL_ASPM_L1 0x2U
#define FAKE_CLOCK_STEP_NS 1000000ULL
#define PM_D3_DELAY_NS 10000000ULL
#define HOST_BRIDGE_ID 0x59048086U
#define HOST_BRIDGE_MCHBAR 0x48
#define HOST_BRIDGE_MCHBAR_VALUE 0xfed10001U
#define ISA_BRIDGE_ID 0x9d4e8086U
#define ISA_BRIDGE_CLASS_REV 0x06010021U
#define ISA_BRIDGE_CLASS 0x060100U

static u32 cfg[CFG_DWORDS];
static unsigned int write_log[WRITE_LOG_MAX];
static unsigned int writes;
static unsigned long long fake_clock;
static int isa_present;

unsigned long long k_pcicfg_read(unsigned long long offset)
{
	return offset < CFG_BYTES ? cfg[offset / 4] : 0xffffffffULL;
}

void k_pcicfg_write(unsigned long long offset, unsigned long long value)
{
	if (offset >= CFG_BYTES)
		return;
	cfg[offset / 4] = (u32)value;
	if (writes < WRITE_LOG_MAX)
		write_log[writes] = (unsigned int)offset;
	writes++;
}

/* Chipset window: a host bridge and (switchable) an ISA bridge answer, everything else reads as absent. */
unsigned long long k_platcfg_read(unsigned long long devfn, unsigned long long offset)
{
	if (offset >= CFG_BYTES)
		return 0xffffffffULL;
	if (devfn == PCI_DEVFN(0x1f, 0) && isa_present) {
		if (offset == 0)
			return ISA_BRIDGE_ID;
		return offset == 8 ? ISA_BRIDGE_CLASS_REV : 0;
	}
	if (devfn != 0)
		return 0xffffffffULL;
	if (offset == 0)
		return HOST_BRIDGE_ID;
	return offset == HOST_BRIDGE_MCHBAR ? HOST_BRIDGE_MCHBAR_VALUE : 0;
}

unsigned long long k_clock_ns(void)
{
	fake_clock += FAKE_CLOCK_STEP_NS;
	return fake_clock;
}

/* pci_dev.c's BAR and name helpers link against these; the tests below never reach them. */
unsigned long long k_ioremap(unsigned long long phys, unsigned long long size)
{
	(void)phys;
	(void)size;
	return 0;
}

void lkpi_mmio_note_mapping(u64 virt)
{
	(void)virt;
}

int pci_request_region(struct pci_dev *dev, int bar, const char *name)
{
	(void)dev;
	(void)bar;
	(void)name;
	return 0;
}

int snprintf(char *buf, size_t size, const char *fmt, ...)
{
	(void)fmt;
	if (size)
		buf[0] = 0;
	return 0;
}

void *kmalloc(size_t size, gfp_t flags)
{
	return kzalloc(size, flags);
}

static void reset_cfg(void)
{
	memset(cfg, 0, sizeof(cfg));
	cfg[0] = 0x15e71002U;
	cfg[1] = PCI_STATUS_CAP_LIST_BIT | 0x7U;
	cfg[CAP_POINTER / 4] = CAP_PM;
	cfg[CAP_PM / 4] = PM_CAP_PME_D3HOT | (CAP_EXP << 8) | 0x01U;
	cfg[CAP_EXP / 4] = 0x0002U << 16 | 0x10U;
	cfg[EXP_LNKCAP / 4] = LNKCAP_8GT_X16;
	cfg[EXP_LNKCTL / 4] = LNKSTA_5GT_X8;
	writes = 0;
}

#define pc_check(cond, name) check(cond, "pci: ", name)

static void test_power_state(struct pci_dev *dev)
{
	unsigned long long before;

	reset_cfg();
	pc_check(pci_find_capability(dev, 0x01) == CAP_PM && pci_find_capability(dev, 0x10) == CAP_EXP,
		 "capability walk finds PM and PCIe");
	before = fake_clock;
	pc_check(pci_set_power_state(dev, PCI_D3hot) == 0 && (cfg[PM_CTRL / 4] & 3U) == 3U, "D3hot lands in PMCSR");
	pc_check(fake_clock - before >= PM_D3_DELAY_NS, "entering D3hot waits the 10 ms PCI PM delay");
	before = fake_clock;
	pc_check(pci_set_power_state(dev, PCI_D0) == 0 && (cfg[PM_CTRL / 4] & 3U) == 0, "D0 lands in PMCSR");
	pc_check(fake_clock - before >= PM_D3_DELAY_NS, "leaving D3hot waits the 10 ms PCI PM delay");
	writes = 0;
	pci_set_power_state(dev, PCI_D0);
	pc_check(writes == 0, "the current state is not written again");
	pc_check(pci_set_power_state(dev, PCI_D3cold) == 0 && (cfg[PM_CTRL / 4] & 3U) == 3U,
		 "D3cold is clamped to D3hot (no platform power control)");
}

static void test_wake(struct pci_dev *dev)
{
	reset_cfg();
	pc_check(pci_wake_from_d3(dev, true) == 0 && (cfg[PM_CTRL / 4] & 0x100U), "wake enable sets PME_En");
	pc_check(pci_wake_from_d3(dev, false) == 0 && !(cfg[PM_CTRL / 4] & 0x100U), "wake disable clears PME_En");
	cfg[CAP_PM / 4] &= ~PM_CAP_PME_D3HOT;
	pc_check(pci_wake_from_d3(dev, true) == -EINVAL, "wake enable without PME from D3hot is refused");
}

static void test_saved_state(struct pci_dev *dev)
{
	struct pci_saved_state *state;

	reset_cfg();
	pci_save_state(dev);
	cfg[1] = 0;
	cfg[4] = 0xdead0000U;
	writes = 0;
	pci_restore_state(dev);
	pc_check(cfg[1] == (PCI_STATUS_CAP_LIST_BIT | 0x7U) && cfg[4] == 0, "restore brings the saved header back");
	pc_check(writes == 16 && write_log[14] == 4 && write_log[15] == 0,
		 "restore writes top down, the command register comes back last");
	state = pci_store_saved_state(dev);
	cfg[4] = 0x1234U;
	pci_save_state(dev);
	pc_check(state && pci_load_saved_state(dev, state) == 0 && dev->saved_config_space[4] == 0,
		 "store/load round-trips the saved config space");
	kfree(state);
}

static void test_presence(struct pci_dev *dev)
{
	reset_cfg();
	pc_check(pci_device_is_present(dev), "a function with a vendor id is present");
	cfg[0] = 0xffffffffU;
	pc_check(!pci_device_is_present(dev), "all-ones vendor id means surprise-removed");
	reset_cfg();
	cfg[EXP_DEVSTA / 4] = DEVSTA_TRPND;
	pc_check(!pci_wait_for_pending_transaction(dev), "a pending transaction is reported");
	cfg[EXP_DEVSTA / 4] = 0;
	pc_check(pci_wait_for_pending_transaction(dev), "no pending transaction once TRPND clears");
}

static void test_link(struct pci_dev *dev)
{
	struct pci_dev *limit = NULL;
	enum pci_bus_speed speed = PCI_SPEED_UNKNOWN;
	enum pcie_link_width width = PCIE_LNK_WIDTH_UNKNOWN;

	reset_cfg();
	pc_check(pcie_get_speed_cap(dev) == PCIE_SPEED_8_0GT, "speed cap from LNKCAP");
	pc_check(pcie_get_width_cap(dev) == PCIE_LNK_X16, "width cap from LNKCAP");
	pc_check(pcie_bandwidth_available(dev, &limit, &speed, &width) == 8 * 4000U,
		 "bandwidth = lanes x encoded Mb/s of the current link");
	pc_check(limit == dev && speed == PCIE_SPEED_5_0GT && width == PCIE_LNK_X8, "current link speed and width");
	pc_check(!pcie_aspm_enabled(dev), "ASPM off");
	cfg[EXP_LNKCTL / 4] |= LNKCTL_ASPM_L1;
	pc_check(pcie_aspm_enabled(dev), "ASPM L1 enabled");
}

static void test_chipset_window(struct pci_dev *dev)
{
	struct pci_bus bus = { .number = 0 };
	struct pci_dev *bridge;
	u32 word = 0;
	u16 half = 0;

	reset_cfg();
	dev->bus = &bus;
	dev->devfn = PCI_DEVFN(2, 0);
	lkpi_pci_platform_attach(dev);
	pc_check(!pci_get_domain_bus_and_slot(0, 0, PCI_DEVFN(0, 0)), "without an opted-in window there is no host bridge");
	lkpi_pci_chipset_window(k_platcfg_read);
	bridge = pci_get_domain_bus_and_slot(0, 0, PCI_DEVFN(0, 0));
	pc_check(bridge && bridge != dev && bridge->device == 0x5904, "host bridge 00.0 is found");
	if (!bridge)
		return;
	pc_check(!pci_get_domain_bus_and_slot(0, 0, PCI_DEVFN(0x1f, 0)), "an absent chipset function is not found");
	isa_present = 1;
	lkpi_pci_chipset_window(k_platcfg_read);
	pc_check(pci_get_class(ISA_BRIDGE_CLASS, NULL) && pci_get_class(ISA_BRIDGE_CLASS, NULL)->device == 0x9d4e,
		 "the ISA bridge is found by class (PCH detection)");
	pc_check(!pci_get_class(ISA_BRIDGE_CLASS, pci_get_class(ISA_BRIDGE_CLASS, NULL)), "the class walk ends");
	pc_check(pci_get_domain_bus_and_slot(0, 0, PCI_DEVFN(2, 0)) == dev, "the bound function is found by address");
	pci_read_config_dword(bridge, HOST_BRIDGE_MCHBAR, &word);
	pc_check(word == HOST_BRIDGE_MCHBAR_VALUE, "reads go to the host bridge");
	pc_check(pci_write_config_dword(bridge, HOST_BRIDGE_MCHBAR, 0) == -EPERM && writes == 0,
		 "writes to the host bridge are refused");
	pci_set_master(bridge);
	pc_check(writes == 0, "bus mastering is never set on the host bridge");
	pci_bus_read_config_word(&bus, PCI_DEVFN(0, 0), 2, &half);
	pc_check(half == 0x5904, "bus accessors reach the addressed function");
	pc_check(pci_bus_read_config_word(&bus, PCI_DEVFN(4, 0), 0, &half) == -ENODEV && half == 0xffff,
		 "bus accessors never answer for an unknown function");
	lkpi_pci_platform_attach(dev);
	pc_check(!pci_get_domain_bus_and_slot(0, 0, PCI_DEVFN(0, 0)), "a new binding does not inherit the previous window");
}

int harness_main(void)
{
	static struct pci_dev dev;

	test_power_state(&dev);
	test_wake(&dev);
	test_saved_state(&dev);
	test_presence(&dev);
	test_link(&dev);
	test_chipset_window(&dev);
	out("pci: result pass=");
	out_num(passed);
	out(" fail=");
	out_num(failed);
	out("\n");
	return failed ? 1 : 0;
}
