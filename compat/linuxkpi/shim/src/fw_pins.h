/* SPDX-License-Identifier: GPL-2.0-only */
/* Firmware a driver module needs from the store. compat/linuxkpi/fwpins.sh writes the pin table. */
#ifndef LKPI_FW_PINS_H
#define LKPI_FW_PINS_H

#include <linux/types.h>

struct lkpi_fw_pin {
	const char *name;
	unsigned long cap;
	unsigned char hash[32];
};

int lkpi_firmware_register(const char *name, const void *data, size_t size);
int lkpi_firmware_load(const char *name, const unsigned char *hash, size_t cap);
int lkpi_firmware_load_pins(const struct lkpi_fw_pin *pins, unsigned int count);
void lkpi_firmware_clear(void);

#endif
