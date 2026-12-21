#include "lkpi_common.h"
#include <linux/pci.h>
#include <linux/slab.h>
#include <osum/osum_if.h>

/* Power state, saved config space and device presence of the one bound PCI function (config access goes through
 * k_pcicfg_*, which only ever reaches that function). */

#define LKPI_PCI_CAP_ID_PM 0x01
#define LKPI_PCI_PM_CTRL 4
#define LKPI_PCI_PM_CTRL_STATE_MASK 0x3U
#define LKPI_PCI_PM_CTRL_PME_ENABLE 0x100U
#define LKPI_PCI_PM_CAP_PME_D3HOT 0x40000000U
#define LKPI_PCI_EXP_DEVSTA 10
#define LKPI_PCI_EXP_DEVSTA_TRPND 0x20U
#define LKPI_PCI_VENDOR_ABSENT 0xffffU
/* PCI PM 1.2: software must wait 10 ms after a D3hot <-> D0 transition before touching the function. */
#define LKPI_PCI_PM_D3_DELAY_NS 10000000ULL
#define LKPI_PCI_SAVED_DWORDS 16

struct pci_saved_state {
	u32 config_space[LKPI_PCI_SAVED_DWORDS];
};

static void pm_settle(void)
{
	unsigned long long start = k_clock_ns();

	while (k_clock_ns() - start < LKPI_PCI_PM_D3_DELAY_NS)
		;
}

int pci_save_state(struct pci_dev *dev)
{
	int i;

	for (i = 0; i < LKPI_PCI_SAVED_DWORDS; i++)
		pci_read_config_dword(dev, i * 4, &dev->saved_config_space[i]);
	return 0;
}

void pci_restore_state(struct pci_dev *dev)
{
	int i;

	/* Linux order: from the top down, so the command register (BAR decode, bus master) comes back last. */
	for (i = LKPI_PCI_SAVED_DWORDS - 1; i >= 0; i--)
		pci_write_config_dword(dev, i * 4, dev->saved_config_space[i]);
}

struct pci_saved_state *pci_store_saved_state(struct pci_dev *dev)
{
	struct pci_saved_state *state = kmalloc(sizeof(*state), GFP_KERNEL);

	if (!state)
		return NULL;
	memcpy(state->config_space, dev->saved_config_space, sizeof(state->config_space));
	return state;
}

int pci_load_saved_state(struct pci_dev *dev, struct pci_saved_state *state)
{
	if (!state)
		return 0;
	memcpy(dev->saved_config_space, state->config_space, sizeof(state->config_space));
	return 0;
}

void pci_d3cold_disable(struct pci_dev *dev)
{
	if (dev)
		dev->bridge_d3 = 0;
}

void pci_d3cold_enable(struct pci_dev *dev)
{
	if (dev)
		dev->bridge_d3 = 1;
}

int pci_set_power_state(struct pci_dev *dev, pci_power_t state)
{
	int pm = pci_find_capability(dev, LKPI_PCI_CAP_ID_PM);
	u16 ctrl;
	pci_power_t target = state > PCI_D3hot ? PCI_D3hot : state;

	if (!pm)
		return state == PCI_D0 ? 0 : -EIO;
	pci_read_config_word(dev, pm + LKPI_PCI_PM_CTRL, &ctrl);
	if ((pci_power_t)(ctrl & LKPI_PCI_PM_CTRL_STATE_MASK) == target)
		return 0;
	pci_write_config_word(dev, pm + LKPI_PCI_PM_CTRL, (ctrl & ~LKPI_PCI_PM_CTRL_STATE_MASK) | (u16)target);
	if (target == PCI_D3hot || (ctrl & LKPI_PCI_PM_CTRL_STATE_MASK) == PCI_D3hot)
		pm_settle();
	return 0;
}

int pci_wake_from_d3(struct pci_dev *dev, bool enable)
{
	int pm = pci_find_capability(dev, LKPI_PCI_CAP_ID_PM);
	u32 cap;
	u16 ctrl;

	if (!pm)
		return enable ? -EINVAL : 0;
	pci_read_config_dword(dev, pm, &cap);
	if (enable && !(cap & LKPI_PCI_PM_CAP_PME_D3HOT))
		return -EINVAL;
	pci_read_config_word(dev, pm + LKPI_PCI_PM_CTRL, &ctrl);
	ctrl = enable ? ctrl | LKPI_PCI_PM_CTRL_PME_ENABLE : ctrl & ~LKPI_PCI_PM_CTRL_PME_ENABLE;
	pci_write_config_word(dev, pm + LKPI_PCI_PM_CTRL, ctrl);
	return 0;
}

bool pci_device_is_present(struct pci_dev *dev)
{
	u16 vendor;

	pci_read_config_word(dev, 0, &vendor);
	return vendor != LKPI_PCI_VENDOR_ABSENT;
}

bool pci_wait_for_pending_transaction(struct pci_dev *dev)
{
	u16 status;

	if (pcie_capability_read_word(dev, LKPI_PCI_EXP_DEVSTA, &status))
		return true;
	return !(status & LKPI_PCI_EXP_DEVSTA_TRPND);
}

/* No function-level reset path to the kernel yet: callers fall back to their own (amdgpu: mode-2/BACO via SMU). */
int pci_reset_function(struct pci_dev *dev)
{
	(void)dev;
	return -ENOTTY;
}

/* No ACPI power resources for D3cold are exposed, so D3cold is never entered. */
bool pci_pr3_present(struct pci_dev *dev)
{
	(void)dev;
	return false;
}

/* The ROM BAR is not mapped: APUs carry the VBIOS in VRAM or the ACPI VFCT table, which drivers try first. */
void __iomem *pci_map_rom(struct pci_dev *pdev, size_t *size)
{
	(void)pdev;
	*size = 0;
	return NULL;
}

void pci_unmap_rom(struct pci_dev *pdev, void __iomem *rom)
{
	(void)pdev;
	(void)rom;
}

/* A module sees only the function it is bound to; lookups of other functions find nothing. */
struct pci_dev *pci_get_domain_bus_and_slot(int domain, unsigned int bus, unsigned int devfn)
{
	(void)domain;
	(void)bus;
	(void)devfn;
	return NULL;
}

struct pci_dev *pci_get_base_class(unsigned int class, struct pci_dev *from)
{
	(void)class;
	(void)from;
	return NULL;
}
