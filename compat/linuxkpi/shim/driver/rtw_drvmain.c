#include "../src/flow.h"
#include "../src/lkpi.h"
#include "../src/wifi.h"
#include "rtw_diag.h"
#include "rtw_scan.h"
#include "lkpi_fw_table.h"

#define RTW_PUMP_ROUNDS 3000

int lkpi_init_rtw89_8852be_driver_init(void);
void lkpi_exit_rtw89_8852be_driver_exit(void);
int lkpi_module_init(u64 state) __asm__("module_init");
void lkpi_module_exit(u64 state) __asm__("module_exit");

int lkpi_module_init(u64 state)
{
	int rc = lkpi_pci_attach(state);

	if (rc)
		return rc;
	rc = lkpi_firmware_load_pins(lkpi_fw_pins, ARRAY_SIZE(lkpi_fw_pins));
	if (rc)
		return rc;
	rc = lkpi_init_rtw89_8852be_driver_init();
	if (rc) {
		lkpi_firmware_clear();
		return rc;
	}
	rc = lkpi_probe_or_teardown(lkpi_module_exit, state);
	if (rc)
		return rc;
	rtw_diag_install();
	rtw_scan_install();
	if (lkpi_wifi_glue_attach_when_ready(RTW_PUMP_ROUNDS))
		_printk("lkpi: rtw89 radio not registered after %d rounds\n", RTW_PUMP_ROUNDS);
	return 0;
}

void lkpi_module_exit(u64 state)
{
	(void)state;
	lkpi_wifi_glue_detach();
	lkpi_exit_rtw89_8852be_driver_exit();
	lkpi_flows_drain(); /* nothing of the driver may stay parked once its code is gone */
	lkpi_firmware_clear();
}
