#include "lkpi.h"

/* Entry of the Wi-Fi base module; the DRM base module has its own (../drmrt/drm_main.c) because it also starts the DRM core. */
int lkpi_wifi_base_init(u64 state) __asm__("module_init");
void lkpi_wifi_base_exit(u64 state) __asm__("module_exit");

int lkpi_wifi_base_init(u64 state)
{
	return lkpi_shim_start(state);
}

void lkpi_wifi_base_exit(u64 state)
{
	lkpi_shim_stop(state);
}
