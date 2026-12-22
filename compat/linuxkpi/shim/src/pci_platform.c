// SPDX-License-Identifier: GPL-2.0-only
/* The PCI functions a module can see: the one it is bound to (full config access through k_pcicfg_*) and, for a module that opts
 * in, the chipset functions a display driver reads but never owns. Every lookup of "another" device goes through this file.
 * The reader is handed in instead of linking k_platcfg_read here: this file is part of every module set, and a kernel symbol
 * named here would keep Wi-Fi modules from loading on a kernel that does not have it. */
#include "lkpi_common.h"
#include <linux/pci.h>

#define CFG_ID 0x00
#define CFG_CLASS_REV 0x08
#define CFG_SUBSYSTEM 0x2c
#define ABSENT_VENDOR 0xffff

/* Bus 0: host bridge 00.0 (GMCH control, MCHBAR) and ISA bridge 1f.0 (its id names the PCH behind the panel). The kernel
 * refuses every other devfn, so a new entry needs the matching one in kernel/bus/drvhw.fi. */
static const unsigned int platform_devfn[] = { PCI_DEVFN(0x00, 0), PCI_DEVFN(0x1f, 0) };

#define PLATFORM_COUNT (sizeof(platform_devfn) / sizeof(platform_devfn[0]))

static struct pci_dev *bound_function;
static struct pci_dev platform[PLATFORM_COUNT];
static struct pci_bus platform_bus;
static lkpi_chipset_read_t chipset_read;

u32 lkpi_pci_platform_dword(unsigned int devfn, unsigned int offset)
{
	return chipset_read ? (u32)chipset_read(devfn, offset) : ~0U;
}

static void read_platform_function(struct pci_dev *dev, unsigned int devfn)
{
	u32 id = lkpi_pci_platform_dword(devfn, CFG_ID);
	u32 class_rev, subsystem;

	memset(dev, 0, sizeof(*dev));
	dev->devfn = devfn;
	dev->bus = &platform_bus;
	dev->vendor = (u16)id;
	dev->device = (u16)(id >> 16);
	if (dev->vendor == ABSENT_VENDOR)
		return;
	class_rev = lkpi_pci_platform_dword(devfn, CFG_CLASS_REV);
	subsystem = lkpi_pci_platform_dword(devfn, CFG_SUBSYSTEM);
	dev->class = class_rev >> 8;
	dev->revision = (u8)class_rev;
	dev->subsystem_vendor = (u16)subsystem;
	dev->subsystem_device = (u16)(subsystem >> 16);
}

static void scan_platform(void)
{
	unsigned int i;

	for (i = 0; i < PLATFORM_COUNT; i++)
		read_platform_function(&platform[i], platform_devfn[i]);
}

/* A new binding starts without a window: the previous reader may live in a module that is gone by now. */
void lkpi_pci_platform_attach(struct pci_dev *bound)
{
	bound_function = bound;
	chipset_read = NULL;
	scan_platform();
}

void lkpi_pci_chipset_window(lkpi_chipset_read_t read)
{
	chipset_read = read;
	scan_platform();
}

bool lkpi_pci_is_platform(const struct pci_dev *dev)
{
	unsigned int i;

	for (i = 0; i < PLATFORM_COUNT; i++)
		if (dev == &platform[i])
			return true;
	return false;
}

/* Index 0 is the bound function; chipset functions follow. The bound one wins when a devfn is both. */
static struct pci_dev *visible(unsigned int index)
{
	struct pci_dev *dev;

	if (index == 0)
		return bound_function;
	dev = &platform[index - 1];
	if (!bound_function || dev->vendor == ABSENT_VENDOR)
		return NULL;
	if (bound_function->bus->number == 0 && bound_function->devfn == dev->devfn)
		return NULL;
	return dev;
}

struct pci_dev *pci_get_domain_bus_and_slot(int domain, unsigned int bus, unsigned int devfn)
{
	unsigned int i;

	for (i = 0; i <= PLATFORM_COUNT; i++) {
		struct pci_dev *dev = visible(i);

		if (dev && domain == 0 && dev->bus->number == bus && dev->devfn == devfn)
			return dev;
	}
	return NULL;
}

struct pci_dev *pci_get_class(unsigned int class, struct pci_dev *from)
{
	bool past_from = !from;
	unsigned int i;

	for (i = 0; i <= PLATFORM_COUNT; i++) {
		struct pci_dev *dev = visible(i);

		if (!dev)
			continue;
		if (past_from && dev->class == class)
			return dev;
		if (dev == from)
			past_from = true;
	}
	return NULL;
}

static struct pci_dev *on_bus(const struct pci_bus *bus, unsigned int devfn)
{
	return pci_get_domain_bus_and_slot(0, bus->number, devfn);
}

int pci_bus_read_config_byte(struct pci_bus *bus, unsigned int devfn, int where, u8 *val)
{
	struct pci_dev *dev = on_bus(bus, devfn);

	*val = 0xff;
	return dev ? pci_read_config_byte(dev, where, val) : -ENODEV;
}

int pci_bus_read_config_word(struct pci_bus *bus, unsigned int devfn, int where, u16 *val)
{
	struct pci_dev *dev = on_bus(bus, devfn);

	*val = 0xffff;
	return dev ? pci_read_config_word(dev, where, val) : -ENODEV;
}

int pci_bus_write_config_byte(struct pci_bus *bus, unsigned int devfn, int where, u8 val)
{
	struct pci_dev *dev = on_bus(bus, devfn);

	return dev ? pci_write_config_byte(dev, where, val) : -ENODEV;
}
