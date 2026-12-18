// SPDX-License-Identifier: GPL-2.0-only
// shim/drmrt/i2c.c: adapter numbering and lookup, the transfer path with its quirk checks, the retry rule for -EAGAIN and
// the bus lock being held around a transfer. A fake algorithm records what the core hands it.
#include <linux/i2c.h>
#include <linux/errno.h>
#include "drmtest.h"

#define TIMEOUT_TICKS 2
#define RETRIES 2

static int xfers;
static int fail_first;
static int lock_held_in_xfer;

static int fake_xfer(struct i2c_adapter *adap, struct i2c_msg *msgs, int num)
{
	(void)msgs;
	xfers++;
	lock_held_in_xfer = adap->bus_lock.locked;
	if (fail_first > 0) {
		fail_first--;
		return -EAGAIN;
	}
	return num;
}

static const struct i2c_algorithm fake_algo = { .master_xfer = fake_xfer };
static const struct i2c_algorithm no_xfer_algo = { 0 };

static void init_adapter(struct i2c_adapter *adap, const struct i2c_algorithm *algo, int nr)
{
	*adap = (struct i2c_adapter){ .algo = algo, .nr = nr, .retries = RETRIES, .timeout = TIMEOUT_TICKS };
}

static void test_registry(void)
{
	struct i2c_adapter a, b, c, n;

	init_adapter(&a, &fake_algo, -1);
	init_adapter(&b, &fake_algo, -1);
	i2c_add_adapter(&a);
	i2c_add_adapter(&b);
	drmtest_check(a.nr != b.nr && i2c_get_adapter(a.nr) == &a && i2c_get_adapter(b.nr) == &b, "dynamic adapters get distinct numbers and are found again");
	init_adapter(&n, &fake_algo, a.nr);
	drmtest_check(i2c_add_numbered_adapter(&n) == -EBUSY, "a numbered adapter on a taken number is -EBUSY");
	init_adapter(&c, &fake_algo, 40);
	drmtest_check(i2c_add_numbered_adapter(&c) == 0 && c.nr == 40 && i2c_get_adapter(40) == &c, "a numbered adapter keeps its number");
	i2c_del_adapter(&a);
	drmtest_check(i2c_get_adapter(b.nr) == &b, "removing one adapter keeps the other");
	init_adapter(&n, &fake_algo, -1);
	i2c_add_adapter(&n);
	drmtest_check(n.nr == a.nr, "the lowest free number is reused");
	i2c_del_adapter(&n);
	i2c_del_adapter(&b);
	i2c_del_adapter(&c);
	drmtest_check(i2c_get_adapter(c.nr) == NULL, "a removed adapter is gone");
}

static void test_transfer(void)
{
	struct i2c_adapter adap, bare;
	struct i2c_msg msg = { .addr = 0x50, .flags = 0, .len = 1 };
	static const struct i2c_adapter_quirks quirks = { .flags = I2C_AQ_NO_ZERO_LEN_READ, .max_num_msg = 2, .max_read_len = 4, .max_write_len = 8 };

	init_adapter(&adap, &fake_algo, -1);
	i2c_add_adapter(&adap);
	xfers = 0;
	drmtest_check(i2c_transfer(&adap, &msg, 1) == 1 && xfers == 1, "a transfer reaches the algorithm once and returns its count");
	drmtest_check(lock_held_in_xfer == 1 && adap.bus_lock.locked == 0, "the bus lock is held during the transfer and released after");
	xfers = 0;
	fail_first = RETRIES;
	drmtest_check(i2c_transfer(&adap, &msg, 1) == 1 && xfers == RETRIES + 1, "-EAGAIN is retried up to the retry count");
	xfers = 0;
	fail_first = RETRIES + 5;
	drmtest_check(i2c_transfer(&adap, &msg, 1) == -EAGAIN && xfers == RETRIES + 1, "a bus that never answers gives up with -EAGAIN after the retries");
	fail_first = 0;
	init_adapter(&bare, &no_xfer_algo, -1);
	drmtest_check(i2c_transfer(&bare, &msg, 1) == -EOPNOTSUPP, "an algorithm without master_xfer is -EOPNOTSUPP");
	adap.quirks = &quirks;
	xfers = 0;
	drmtest_check(i2c_transfer(&adap, &msg, 1) == 1, "a short write passes the quirks");
	msg.len = 9;
	drmtest_check(i2c_transfer(&adap, &msg, 1) == -EOPNOTSUPP && xfers == 1, "a write above max_write_len is refused before the bus");
	msg.flags = I2C_M_RD;
	msg.len = 5;
	drmtest_check(i2c_transfer(&adap, &msg, 1) == -EOPNOTSUPP, "a read above max_read_len is refused");
	msg.len = 0;
	drmtest_check(i2c_transfer(&adap, &msg, 1) == -EOPNOTSUPP, "a zero-length read is refused when the adapter cannot do it");
	msg.flags = 0;
	{
		struct i2c_msg three[3] = { msg, msg, msg };

		three[0].len = three[1].len = three[2].len = 1;
		drmtest_check(i2c_transfer(&adap, three, 3) == -EOPNOTSUPP, "more messages than max_num_msg are refused");
	}
	i2c_del_adapter(&adap);
}

void test_i2c(void)
{
	test_registry();
	test_transfer();
}
