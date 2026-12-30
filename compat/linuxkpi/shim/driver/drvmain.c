// SPDX-License-Identifier: GPL-2.0-only
// Entry of a DRM driver module on the base module: binds the PCI function, runs the driver's module_init(), gives the display
// of a KMS driver to the kernel and /dev/dri to a render driver. The build names the driver's init/exit pair (LKPI_DRIVER_INIT/EXIT, see linux/module.h).
#include "../src/flow.h"
#include "../src/lkpi.h"
#include "../src/lkpi_common.h"
#include "../src/fw_pins.h"
#include <linux/pci.h>
#include <osum/drmrt.h>
#ifdef LKPI_FIRMWARE_PINS
#include "lkpi_fw_table.h"
#endif

int LKPI_DRIVER_INIT(void);
void LKPI_DRIVER_EXIT(void);
int lkpi_module_init(u64 state) __asm__("module_init");
void lkpi_module_exit(u64 state) __asm__("module_exit");

/* Display drivers read the host and ISA bridge. Only this entry names k_platcfg_read, see pci_platform.c. */
static unsigned long long read_chipset(unsigned long long devfn, unsigned long long offset)
{
	return k_platcfg_read(devfn, offset);
}

static unsigned long long copy_firmware_table(unsigned long long phys, unsigned long long size, void *dst)
{
	return k_gpu_opregion(phys, size, dst);
}

static int claim_display(const char *driver)
{
	int rc = k_display_claim(lkpi_kernel_state(), driver) ? 0 : -EBUSY;

	_printk("lkpi: display claim for %s %s\n", driver, rc ? "refused" : "granted");
	return rc;
}

static void release_display(void)
{
	(void)k_display_release();
	_printk("lkpi: display released\n");
}

/* Only this entry names the display calls, so the Wi-Fi base module does not import them. */
static const struct lkpi_display_hooks display_hooks = {
	.claim = claim_display,
	.release = release_display,
};

/* One line in the kernel log: which chipset the driver gets to read, so a log from a real machine names the PCH. */
static void report_chipset(void)
{
	struct pci_dev *host = pci_get_domain_bus_and_slot(0, 0, PCI_DEVFN(0, 0));
	struct pci_dev *isa = pci_get_class(PCI_CLASS_BRIDGE_ISA << 8, NULL);

	_printk("lkpi: chipset host bridge %04x:%04x, isa bridge %04x:%04x\n", host ? host->vendor : 0, host ? host->device : 0,
		isa ? isa->vendor : 0, isa ? isa->device : 0);
}

static void serve_firmware(void)
{
#ifdef LKPI_FIRMWARE_PINS
	/* A missing blob is not fatal: the driver decides what works without it, as on Linux. */
	(void)lkpi_firmware_load_pins(lkpi_fw_pins, ARRAY_SIZE(lkpi_fw_pins));
#endif
}

int lkpi_module_init(u64 state)
{
	int rc = lkpi_pci_attach(state);

	if (rc)
		return rc;
#ifdef LKPI_TEST_PCI_ID
	/* Test package: a QEMU device stands in for hardware QEMU does not have. */
	lkpi_pci_test_id(LKPI_TEST_PCI_ID);
#endif
	lkpi_pci_chipset_window(read_chipset);
	lkpi_table_copy_window(copy_firmware_table);
	lkpi_pci_display_hooks(&display_hooks);
	report_chipset();
	lkpi_intel_stolen_reserve();
	serve_firmware();
	rc = LKPI_DRIVER_INIT();
	if (rc) {
		lkpi_flows_drain();
		lkpi_firmware_clear();
		return rc;
	}
	rc = lkpi_probe_or_teardown(lkpi_module_exit, state);
	if (rc)
		return rc;
#ifdef LKPI_DRIVER_HOOKS
	lkpi_driver_hooks_set(&lkpi_driver_hooks);
#endif
	/* A driver without a display (or without a usable mode) still serves its other functions. One that took the boot
	 * display over has to show a picture: else the load fails, and the kernel locks the package and restarts. */
	rc = lkpi_kms_client_attach();
	if (rc && lkpi_pci_display_claimed()) {
		_printk("lkpi: no picture after the display takeover (%d), giving up\n", rc);
		lkpi_module_exit(state);
		return rc;
	}
	(void)lkpi_drm_files_attach();
	/* This module has no periodic tick: work that waited for a lock finishes now. */
	lkpi_flows_drain();
	return 0;
}

void lkpi_module_exit(u64 state)
{
	(void)state;
	lkpi_drm_files_detach();
	lkpi_kms_cursor_detach();
	lkpi_driver_hooks_set(NULL);
	LKPI_DRIVER_EXIT();
	lkpi_flows_drain();
	lkpi_firmware_clear();
}
