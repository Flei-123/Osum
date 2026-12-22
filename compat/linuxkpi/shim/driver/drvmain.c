// SPDX-License-Identifier: GPL-2.0-only
// Entry of a DRM driver module on the base module: binds the PCI function, runs the driver's module_init() and gives the display
// of a KMS driver to the kernel. The build names the driver's init/exit pair (LKPI_DRIVER_INIT/EXIT, see linux/module.h).
#include "../src/lkpi.h"
#include <osum/drmrt.h>

int LKPI_DRIVER_INIT(void);
void LKPI_DRIVER_EXIT(void);
int lkpi_module_init(u64 state) __asm__("module_init");
void lkpi_module_exit(u64 state) __asm__("module_exit");

int lkpi_module_init(u64 state)
{
	int rc = lkpi_pci_attach(state);

	if (rc)
		return rc;
#ifdef LKPI_TEST_PCI_ID
	/* Test package: a QEMU device stands in for hardware QEMU does not have. */
	lkpi_pci_test_id(LKPI_TEST_PCI_ID);
#endif
	rc = LKPI_DRIVER_INIT();
	if (rc)
		return rc;
	rc = lkpi_pci_probe_status();
	/* A driver without a display (or without a usable mode) still serves its other functions. */
	if (!rc)
		(void)lkpi_kms_client_attach();
	return rc;
}

void lkpi_module_exit(u64 state)
{
	(void)state;
	LKPI_DRIVER_EXIT();
}
