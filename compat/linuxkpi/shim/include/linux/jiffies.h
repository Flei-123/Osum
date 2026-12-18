/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_JIFFIES_H
#define LKPI_LINUX_JIFFIES_H
#include <linux/types.h>
#define HZ 250
/* Largest relative timeout in jiffies: half the signed range, the Linux value. */
#define MAX_JIFFY_OFFSET (((long)(~0UL >> 1) >> 1) - 1)
#define MSEC_PER_SEC 1000L
#define USEC_PER_SEC 1000000L
#define NSEC_PER_SEC 1000000000L
#define USEC_PER_MSEC 1000L
#define NSEC_PER_MSEC 1000000L
#define NSEC_PER_USEC 1000L
#define INITIAL_JIFFIES ((unsigned long)-300 * HZ)
extern volatile unsigned long jiffies;
extern u64 jiffies_64;
#define time_after(a, b) ((long)((b) - (a)) < 0)
#define time_before(a, b) time_after(b, a)
#define time_after_eq(a, b) ((long)((a) - (b)) >= 0)
#define time_before_eq(a, b) time_after_eq(b, a)
/* Wrap-safe on a 32-bit counter: the difference is read as signed 32 bits. */
#define time_after32(a, b) ((s32)((u32)(b) - (u32)(a)) < 0)
#define time_in_range(a, b, c) (time_after_eq(a, b) && time_before_eq(a, c))
#define time_is_after_jiffies(a) time_before(jiffies, a)
#define time_is_before_jiffies(a) time_after(jiffies, a)
unsigned long round_jiffies(unsigned long j);
unsigned long round_jiffies_relative(unsigned long j);
static inline u64 get_jiffies_64(void) { return jiffies_64; }
static inline unsigned long round_jiffies_up(unsigned long j) { return round_jiffies(j); }
static inline unsigned long round_jiffies_up_relative(unsigned long j) { return round_jiffies_relative(j); }
static inline u64 jiffies_to_nsecs(unsigned long j) { return (u64)j * (NSEC_PER_SEC / HZ); }
static inline u64 nsecs_to_jiffies64(u64 n) { return n / (NSEC_PER_SEC / HZ); }
static inline unsigned int jiffies_delta_to_msecs(long delta) { return delta < 0 ? 0 : (unsigned int)delta * (MSEC_PER_SEC / HZ); }
static inline unsigned long msecs_to_jiffies(unsigned int m) { return ((unsigned long)m * HZ + MSEC_PER_SEC - 1) / MSEC_PER_SEC; }
static inline unsigned long nsecs_to_jiffies(u64 n) { return (unsigned long)(n / (NSEC_PER_SEC / HZ)); }
static inline unsigned long usecs_to_jiffies(unsigned int u) { return ((unsigned long)u * HZ + USEC_PER_SEC - 1) / USEC_PER_SEC; }
static inline unsigned int jiffies_to_msecs(unsigned long j) { return j * (MSEC_PER_SEC / HZ); }
static inline unsigned int jiffies_to_usecs(unsigned long j) { return j * (USEC_PER_SEC / HZ); }
#endif
