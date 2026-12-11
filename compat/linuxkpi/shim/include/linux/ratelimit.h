/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_RATELIMIT_H
#define LKPI_LINUX_RATELIMIT_H
#include <linux/types.h>
#include <linux/spinlock.h>
struct ratelimit_state { raw_spinlock_t lock; int interval; int burst; int printed; int missed; unsigned long begin; unsigned long flags; };
#define DEFAULT_RATELIMIT_INTERVAL (5 * HZ)
#define DEFAULT_RATELIMIT_BURST 10
#define RATELIMIT_STATE_INIT(name, interval_init, burst_init) { .interval = (interval_init), .burst = (burst_init) }
#define DEFINE_RATELIMIT_STATE(name, interval_init, burst_init) struct ratelimit_state name = RATELIMIT_STATE_INIT(name, interval_init, burst_init)
#define ratelimit_state_init(rs, interval_init, burst_init) do { (rs)->interval = (interval_init); (rs)->burst = (burst_init); (rs)->printed = 0; (rs)->missed = 0; } while (0)
int ___ratelimit(struct ratelimit_state *rs, const char *func);
#define __ratelimit(state) ___ratelimit(state, __func__)
#define RATELIMIT_MSG_ON_RELEASE (1UL << 0)
#define RATELIMIT_INITIALIZED (1UL << 1)
static inline void ratelimit_set_flags(struct ratelimit_state *rs, unsigned long flags) { rs->flags = flags; }
#endif
