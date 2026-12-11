/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_IOPOLL_H
#define LKPI_LINUX_IOPOLL_H
#include <linux/ktime.h>
#include <linux/delay.h>
#include <linux/io.h>

#ifndef cpu_relax
#define cpu_relax() __asm__ volatile("pause" ::: "memory")
#endif

#define read_poll_timeout(op, val, cond, sleep_us, timeout_us, sleep_before_read, args...) \
({ \
	u64 lkpi_timeout_us = (timeout_us); \
	unsigned long lkpi_sleep_us = (sleep_us); \
	ktime_t lkpi_deadline = ktime_add_us(ktime_get(), lkpi_timeout_us); \
	if ((sleep_before_read) && lkpi_sleep_us) \
		usleep_range((lkpi_sleep_us >> 2) + 1, lkpi_sleep_us); \
	for (;;) { \
		(val) = op(args); \
		if (cond) \
			break; \
		if (lkpi_timeout_us && ktime_compare(ktime_get(), lkpi_deadline) > 0) { \
			(val) = op(args); \
			break; \
		} \
		if (lkpi_sleep_us) \
			usleep_range((lkpi_sleep_us >> 2) + 1, lkpi_sleep_us); \
		cpu_relax(); \
	} \
	(cond) ? 0 : -ETIMEDOUT; \
})

#define read_poll_timeout_atomic(op, val, cond, delay_us, timeout_us, delay_before_read, args...) \
({ \
	u64 lkpi_timeout_us = (timeout_us); \
	unsigned long lkpi_delay_us = (delay_us); \
	ktime_t lkpi_deadline = ktime_add_us(ktime_get(), lkpi_timeout_us); \
	if ((delay_before_read) && lkpi_delay_us) \
		udelay(lkpi_delay_us); \
	for (;;) { \
		(val) = op(args); \
		if (cond) \
			break; \
		if (lkpi_timeout_us && ktime_compare(ktime_get(), lkpi_deadline) > 0) { \
			(val) = op(args); \
			break; \
		} \
		if (lkpi_delay_us) \
			udelay(lkpi_delay_us); \
		cpu_relax(); \
	} \
	(cond) ? 0 : -ETIMEDOUT; \
})

#define readx_poll_timeout(op, addr, val, cond, sleep_us, timeout_us) \
	read_poll_timeout(op, val, cond, sleep_us, timeout_us, false, addr)
#define readx_poll_timeout_atomic(op, addr, val, cond, delay_us, timeout_us) \
	read_poll_timeout_atomic(op, val, cond, delay_us, timeout_us, false, addr)
#define readb_poll_timeout(addr, val, cond, sleep_us, timeout_us) \
	readx_poll_timeout(readb, addr, val, cond, sleep_us, timeout_us)
#define readl_poll_timeout(addr, val, cond, sleep_us, timeout_us) \
	readx_poll_timeout(readl, addr, val, cond, sleep_us, timeout_us)
#define readl_poll_timeout_atomic(addr, val, cond, delay_us, timeout_us) \
	readx_poll_timeout_atomic(readl, addr, val, cond, delay_us, timeout_us)
#endif
