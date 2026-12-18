/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_I2C_ALGO_BIT_H
#define LKPI_LINUX_I2C_ALGO_BIT_H
#include <linux/i2c.h>
/* Bit-banged I2C over two GPIO-like lines: the driver supplies set/get callbacks. */
struct i2c_algo_bit_data {
	void *data;
	void (*setsda)(void *data, int state);
	void (*setscl)(void *data, int state);
	int (*getsda)(void *data);
	int (*getscl)(void *data);
	int (*pre_xfer)(struct i2c_adapter *adap);
	void (*post_xfer)(struct i2c_adapter *adap);
	int udelay;
	int timeout;
	bool can_do_atomic;
};
int i2c_bit_add_bus(struct i2c_adapter *adap);
extern const struct i2c_algorithm i2c_bit_algo;
#endif
