/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_I2C_H
#define LKPI_LINUX_I2C_H
#include <linux/device.h>
#include <linux/mutex.h>
#include <linux/mod_devicetable.h>
/* struct i2c_msg, I2C_M_* and I2C_FUNC_* are the user ABI. */
#include <uapi/linux/i2c.h>
/* DDC/AUX channels of the display helpers are I2C adapters; the algorithm behind them is the driver's. */
struct i2c_adapter;
struct i2c_algorithm {
	int (*master_xfer)(struct i2c_adapter *adap, struct i2c_msg *msgs, int num);
	u32 (*functionality)(struct i2c_adapter *adap);
};
struct i2c_adapter;
struct i2c_lock_operations {
	void (*lock_bus)(struct i2c_adapter *adapter, unsigned int flags);
	int (*trylock_bus)(struct i2c_adapter *adapter, unsigned int flags);
	void (*unlock_bus)(struct i2c_adapter *adapter, unsigned int flags);
};
struct i2c_adapter {
	struct module *owner;
	unsigned int class;
	const struct i2c_algorithm *algo;
	void *algo_data;
	int timeout;
	int retries;
	struct device dev;
	int nr;
	char name[48];
	struct mutex bus_lock;
	const struct i2c_lock_operations *lock_ops;
};
#define I2C_CLASS_DDC 0x8
#define I2C_MODULE_PREFIX "i2c:"
int i2c_transfer(struct i2c_adapter *adap, struct i2c_msg *msgs, int num);
int i2c_add_adapter(struct i2c_adapter *adap);
void i2c_del_adapter(struct i2c_adapter *adap);
static inline void *i2c_get_adapdata(const struct i2c_adapter *adap) { return dev_get_drvdata(&adap->dev); }
static inline void i2c_set_adapdata(struct i2c_adapter *adap, void *data) { dev_set_drvdata(&adap->dev, data); }
struct i2c_client { unsigned short flags; unsigned short addr; char name[20]; struct i2c_adapter *adapter; struct device dev; };
struct i2c_device_id { char name[20]; unsigned long driver_data; };
struct i2c_board_info { char type[20]; unsigned short flags; unsigned short addr; void *platform_data; };
struct i2c_driver {
	unsigned int class;
	int (*probe)(struct i2c_client *client);
	void (*remove)(struct i2c_client *client);
	const struct i2c_device_id *id_table;
	struct device_driver driver;
};
#endif
