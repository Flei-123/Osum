// SPDX-License-Identifier: GPL-2.0-only
// The I2C core of the DRM drivers: adapter registry (DDC and AUX channels register here, the display helpers look them
// up) and the transfer path with the quirk checks and retry rule of drivers/i2c/i2c-core-base.c. No client/driver
// matching: nothing in the DRM stack binds an I2C driver. Locking is one mutex per adapter, as in Linux.
#include <linux/i2c.h>
#include <linux/list.h>

#define I2C_FIRST_DYNAMIC_NR 0

static LIST_HEAD(adapters);

static struct i2c_adapter *find_adapter(int nr)
{
	struct i2c_adapter *adap;

	list_for_each_entry(adap, &adapters, list) {
		if (adap->nr == nr)
			return adap;
	}
	return NULL;
}

static void default_lock_bus(struct i2c_adapter *adap, unsigned int flags)
{
	(void)flags;
	mutex_lock(&adap->bus_lock);
}

static int default_trylock_bus(struct i2c_adapter *adap, unsigned int flags)
{
	(void)flags;
	return mutex_trylock(&adap->bus_lock);
}

static void default_unlock_bus(struct i2c_adapter *adap, unsigned int flags)
{
	(void)flags;
	mutex_unlock(&adap->bus_lock);
}

static const struct i2c_lock_operations default_lock_ops = {
	.lock_bus = default_lock_bus,
	.trylock_bus = default_trylock_bus,
	.unlock_bus = default_unlock_bus,
};

static int register_adapter(struct i2c_adapter *adap, int nr)
{
	adap->nr = nr;
	if (!adap->lock_ops)
		adap->lock_ops = &default_lock_ops;
	mutex_init(&adap->bus_lock);
	list_add_tail(&adap->list, &adapters);
	return 0;
}

int i2c_add_adapter(struct i2c_adapter *adap)
{
	int nr = I2C_FIRST_DYNAMIC_NR;

	while (find_adapter(nr))
		nr++;
	return register_adapter(adap, nr);
}

int i2c_add_numbered_adapter(struct i2c_adapter *adap)
{
	if (adap->nr == -1)
		return i2c_add_adapter(adap);
	if (find_adapter(adap->nr))
		return -EBUSY;
	return register_adapter(adap, adap->nr);
}

void i2c_del_adapter(struct i2c_adapter *adap)
{
	list_del_init(&adap->list);
}

/* References are not counted: an adapter lives as long as the driver that registered it. */
struct i2c_adapter *i2c_get_adapter(int nr)
{
	return find_adapter(nr);
}

void i2c_put_adapter(struct i2c_adapter *adap)
{
	(void)adap;
}

static int check_for_quirks(struct i2c_adapter *adap, struct i2c_msg *msgs, int num)
{
	const struct i2c_adapter_quirks *q = adap->quirks;
	int i;

	if (!q)
		return 0;
	if (q->max_num_msg && num > q->max_num_msg)
		return -EOPNOTSUPP;
	for (i = 0; i < num; i++) {
		bool is_read = msgs[i].flags & I2C_M_RD;
		u16 max_len = is_read ? q->max_read_len : q->max_write_len;

		if (max_len && msgs[i].len > max_len)
			return -EOPNOTSUPP;
		if (!msgs[i].len && (q->flags & (is_read ? I2C_AQ_NO_ZERO_LEN_READ : I2C_AQ_NO_ZERO_LEN_WRITE)))
			return -EOPNOTSUPP;
	}
	return 0;
}

int __i2c_transfer(struct i2c_adapter *adap, struct i2c_msg *msgs, int num)
{
	unsigned long started = jiffies;
	int ret = 0, attempt;

	if (!adap->algo->master_xfer)
		return -EOPNOTSUPP;
	ret = check_for_quirks(adap, msgs, num);
	if (ret)
		return ret;
	/* A bus that answers -EAGAIN (lost arbitration) is retried until the retry count or the timeout is spent. */
	for (attempt = 0; attempt <= adap->retries; attempt++) {
		ret = adap->algo->master_xfer(adap, msgs, num);
		if (ret != -EAGAIN)
			break;
		if (time_after(jiffies, started + adap->timeout))
			break;
	}
	return ret;
}

int i2c_transfer(struct i2c_adapter *adap, struct i2c_msg *msgs, int num)
{
	int ret;

	if (!adap->algo->master_xfer)
		return -EOPNOTSUPP;
	i2c_lock_bus(adap, I2C_LOCK_SEGMENT);
	ret = __i2c_transfer(adap, msgs, num);
	i2c_unlock_bus(adap, I2C_LOCK_SEGMENT);
	return ret;
}
