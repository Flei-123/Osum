#include "lkpi.h"
#include "lkpi_common.h"

#define PCI_COMMAND 4
#define PCI_COMMAND_IO 0x1U
#define PCI_COMMAND_MEMORY 0x2U
#define PCI_COMMAND_MASK 0x407U
#define PCI_REVISION 8

unsigned long lkpi_fake_mmio_base;

u32 lkpi_fake_mmio_read(unsigned long offset)
{
	return (u32)k_mmio_rd(offset);
}

void lkpi_fake_mmio_write(unsigned long offset, u32 value)
{
	k_mmio_wr(offset, value);
}

void lkpi_mmio_note_mapping(u64 virt)
{
	if (virt && virt == k_mmio_fake())
		lkpi_fake_mmio_base = (unsigned long)virt;
}

static struct pci_dev device;
static struct pci_driver *bound_driver;
static bool attached;
static bool probed;
static int probe_status = -ENODEV;
static const struct lkpi_display_hooks *display_hooks;
/* Set while the bound driver holds the display claim. */
static bool display_claimed;

static bool id_matches(const struct pci_device_id *id, const struct pci_dev *dev)
{
	if (id->vendor != PCI_ANY_ID && id->vendor != dev->vendor)
		return false;
	if (id->device != PCI_ANY_ID && id->device != dev->device)
		return false;
	if (id->subvendor != PCI_ANY_ID && id->subvendor != dev->subsystem_vendor)
		return false;
	if (id->subdevice != PCI_ANY_ID && id->subdevice != dev->subsystem_device)
		return false;
	return !((id->class ^ dev->class) & id->class_mask);
}

const struct pci_device_id *pci_match_id(const struct pci_device_id *ids, struct pci_dev *dev)
{
	const struct pci_device_id *id = ids;

	if (!dev)
		return NULL;
	for (; id && (id->vendor || id->subvendor || id->class_mask); id++) {
		if (id_matches(id, dev))
			return id;
	}
	return NULL;
}

static const struct pci_device_id *find_id(const struct pci_driver *driver,
					   const struct pci_dev *dev)
{
	return pci_match_id(driver->id_table, (struct pci_dev *)dev);
}

int pci_dev_present(const struct pci_device_id *ids)
{
	return attached && pci_match_id(ids, &device) != NULL;
}

static struct pci_bus root_bus;

/* The kernel state word the module was started with: the generic GPU core is addressed through it. */
static u64 kernel_state;

u64 lkpi_kernel_state(void)
{
	return kernel_state;
}

int lkpi_pci_attach(u64 state)
{
	u64 bar[3];
	u64 subsystem;
	u64 class_code;
	unsigned int i;

	if (k_abi() != OSUM_ABI) {
		_printk("lkpi: kernel ABI %llu, shim expects %llu\n", k_abi(), OSUM_ABI);
		return -ENOSYS;
	}
	kernel_state = state;
	memset(&device, 0, sizeof(device));
	subsystem = osum_ctx_read(state, OSUM_CTX_SUBSYSTEM);
	class_code = (osum_ctx_read(state, OSUM_CTX_CLASS) << 8) |
		     (osum_ctx_read(state, OSUM_CTX_PROGIF) & 0xff);
	device.vendor = (u16)osum_ctx_read(state, OSUM_CTX_VENDOR);
	device.device = (u16)osum_ctx_read(state, OSUM_CTX_DEVICE);
	device.subsystem_vendor = (u16)(subsystem >> 16);
	device.subsystem_device = (u16)subsystem;
	device.class = (u32)class_code;
	device.devfn = (u32)osum_ctx_read(state, OSUM_CTX_BDF) & 0xff;
	memset(&root_bus, 0, sizeof(root_bus));
	root_bus.number = (unsigned char)(osum_ctx_read(state, OSUM_CTX_BDF) >> 8);
	device.bus = &root_bus;
	device.irq = (u8)osum_ctx_read(state, OSUM_CTX_IRQ);
	device.revision = (u8)k_pcicfg_read(PCI_REVISION);
	for (i = 0; i < OSUM_BAR_COUNT; i++) {
		struct resource *res = &device.resource[i];

		if (k_pcibar(i, bar) != 0 || bar[1] == 0)
			continue;
		res->start = bar[0];
		res->end = bar[0] + bar[1] - 1;
		res->flags = (bar[2] & OSUM_BAR_IO) ? IORESOURCE_IO : IORESOURCE_MEM;
		if (bar[2] & OSUM_BAR_PREFETCH)
			res->flags |= IORESOURCE_PREFETCH;
	}
	lkpi_pci_platform_attach(&device);
	attached = true;
	probed = false;
	probe_status = -ENODEV;
	return dev_set_name(&device.dev, "%s", pci_name(&device));
}

void lkpi_pci_test_id(u16 vendor, u16 id, u32 class_code)
{
	_printk("lkpi: TEST ID %04x:%04x stands in for %04x:%04x\n", device.vendor, device.device, vendor, id);
	device.vendor = vendor;
	device.device = id;
	device.class = class_code;
}

/*
 * A failing module_init makes the kernel free the module image without calling module_exit. Whatever the driver has
 * registered by then (PCI driver, work, hooks) would point into freed memory, so it has to go before the error returns.
 */
int lkpi_probe_or_teardown(void (*teardown)(u64 state), u64 state)
{
	/* teardown unregisters the PCI driver, which resets probe_status. */
	int rc = probe_status;

	if (rc)
		teardown(state);
	return rc;
}

void lkpi_pci_display_hooks(const struct lkpi_display_hooks *hooks)
{
	display_hooks = hooks;
}

bool lkpi_pci_display_claimed(void)
{
	return display_claimed;
}

static void release_display(void)
{
	if (display_claimed)
		display_hooks->release();
	display_claimed = false;
}

/* The kernel's own scan-out has to let go of the pipes before a display driver programs them. */
static int probe_device(struct pci_driver *driver, const struct pci_device_id *id)
{
	int rc;

	if (display_hooks && (device.class >> 16) == PCI_BASE_CLASS_DISPLAY) {
		rc = display_hooks->claim(driver->name);
		if (rc)
			return rc;
		display_claimed = true;
	}
	rc = driver->probe(&device, id);
	if (rc)
		release_display();
	return rc;
}

/* Linux has run what is still on the shared queues by now, and such work may hold the last reference of the device. */
static void release_device(void)
{
	flush_workqueue(system_highpri_wq);
	flush_workqueue(system_wq);
	flush_workqueue(system_unbound_wq);
	flush_workqueue(system_long_wq);
	lkpi_devres_release(&device.dev);
}

int __pci_register_driver(struct pci_driver *driver, struct module *owner, const char *name)
{
	const struct pci_device_id *id;

	(void)owner;
	(void)name;
	if (!attached || bound_driver)
		return 0;
	id = find_id(driver, &device);
	if (!id) {
		_printk("lkpi: %s: no matching device %04x:%04x\n", driver->name, device.vendor,
			device.device);
		return 0;
	}
	bound_driver = driver;
	probe_status = probe_device(driver, id);
	probed = probe_status == 0;
	if (!probed) {
		_printk("lkpi: %s: probe failed %d\n", driver->name, probe_status);
		release_device();
	}
	return 0;
}

void pci_unregister_driver(struct pci_driver *driver)
{
	if (bound_driver != driver)
		return;
	if (probed && driver->remove)
		driver->remove(&device);
	release_display();
	release_device();
	probed = false;
	bound_driver = NULL;
	probe_status = -ENODEV;
}

int pcim_enable_device(struct pci_dev *dev)
{
	u64 command;

	(void)dev;
	command = k_pcicfg_read(PCI_COMMAND) & PCI_COMMAND_MASK;
	k_pcicfg_write(PCI_COMMAND, command | PCI_COMMAND_IO | PCI_COMMAND_MEMORY);
	return 0;
}

int pci_request_region(struct pci_dev *dev, int bar, const char *name)
{
	(void)name;
	if (bar < 0 || bar >= PCI_NUM_RESOURCES || !dev->resource[bar].flags)
		return -EINVAL;
	if (dev->requested & (1U << bar))
		return -EBUSY;
	dev->requested |= 1U << bar;
	return 0;
}

void pci_release_regions(struct pci_dev *dev)
{
	dev->requested = 0;
}
