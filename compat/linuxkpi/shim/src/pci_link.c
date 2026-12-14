#include "lkpi_common.h"
#include <linux/pci.h>

/* PCIe link capabilities of the bound function, read from its own PCIe capability. Upstream bridges are not visible
 * to a module (pcie_find_root_port() is NULL), so the function's own link is the limit. */

#define LKPI_PCI_EXP_LNKCAP 12
#define LKPI_PCI_EXP_LNKCAP_SLS 0xfU
#define LKPI_PCI_EXP_LNKCAP_MLW_SHIFT 4
#define LKPI_PCI_EXP_LNKCAP_MLW_MASK 0x3fU
#define LKPI_PCI_EXP_LNKSTA_NLW_SHIFT 4
#define LKPI_PCI_EXP_LNKSTA_NLW_MASK 0x3fU
#define LKPI_PCIE_SPEED_CODES 6

/* Link speed code (LNKCAP/LNKSTA, 1 = 2.5 GT/s ... 6 = 64 GT/s) -> enum and Mb/s per lane after encoding
 * (Linux PCIE_SPEED2MBS_ENC: 8b/10b up to 5 GT/s, 128b/130b above, 64 GT/s counted unencoded). */
static const enum pci_bus_speed speed_of_code[LKPI_PCIE_SPEED_CODES + 1] = {
	PCI_SPEED_UNKNOWN, PCIE_SPEED_2_5GT, PCIE_SPEED_5_0GT, PCIE_SPEED_8_0GT,
	PCIE_SPEED_16_0GT, PCIE_SPEED_32_0GT, PCIE_SPEED_64_0GT,
};
static const u32 mbps_of_code[LKPI_PCIE_SPEED_CODES + 1] = { 0, 2000, 4000, 7877, 15754, 31508, 64000 };

static u32 link_cap(struct pci_dev *dev)
{
	u16 lo = 0, hi = 0;

	if (pcie_capability_read_word(dev, LKPI_PCI_EXP_LNKCAP, &lo) ||
	    pcie_capability_read_word(dev, LKPI_PCI_EXP_LNKCAP + 2, &hi))
		return 0;
	return (u32)lo | ((u32)hi << 16);
}

static unsigned int speed_code(u32 field)
{
	unsigned int code = field & LKPI_PCI_EXP_LNKCAP_SLS;

	return code > LKPI_PCIE_SPEED_CODES ? 0 : code;
}

enum pci_bus_speed pcie_get_speed_cap(struct pci_dev *dev)
{
	return speed_of_code[speed_code(link_cap(dev))];
}

enum pcie_link_width pcie_get_width_cap(struct pci_dev *dev)
{
	u32 width = (link_cap(dev) >> LKPI_PCI_EXP_LNKCAP_MLW_SHIFT) & LKPI_PCI_EXP_LNKCAP_MLW_MASK;

	return width ? (enum pcie_link_width)width : PCIE_LNK_WIDTH_UNKNOWN;
}

u32 pcie_bandwidth_available(struct pci_dev *dev, struct pci_dev **limiting_dev, enum pci_bus_speed *speed,
			     enum pcie_link_width *width)
{
	u16 status = 0;
	unsigned int code;
	u32 lanes;

	pcie_capability_read_word(dev, PCI_EXP_LNKSTA, &status);
	code = speed_code(status);
	lanes = (status >> LKPI_PCI_EXP_LNKSTA_NLW_SHIFT) & LKPI_PCI_EXP_LNKSTA_NLW_MASK;
	if (limiting_dev)
		*limiting_dev = dev;
	if (speed)
		*speed = speed_of_code[code];
	if (width)
		*width = lanes ? (enum pcie_link_width)lanes : PCIE_LNK_WIDTH_UNKNOWN;
	return lanes * mbps_of_code[code];
}

bool pcie_aspm_enabled(struct pci_dev *pdev)
{
	u16 ctrl = 0;

	pcie_capability_read_word(pdev, PCI_EXP_LNKCTL, &ctrl);
	return ctrl & PCI_EXP_LNKCTL_ASPMC;
}

/* Linux needs the root port to route AtomicOps; it is not visible here, which Linux also answers with -EINVAL. */
int pci_enable_atomic_ops_to_root(struct pci_dev *dev, u32 cap_mask)
{
	(void)dev;
	(void)cap_mask;
	return -EINVAL;
}
