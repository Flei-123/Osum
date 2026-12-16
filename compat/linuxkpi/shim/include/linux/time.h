/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_TIME_H
#define LKPI_LINUX_TIME_H
#include <linux/jiffies.h>
typedef s64 time64_t;
struct timespec64 { time64_t tv_sec; long tv_nsec; };
struct timespec64 ns_to_timespec64(s64 nsec);
struct timeval { long tv_sec; long tv_usec; };
/* The legacy userspace timespec that uapi headers (sound/asound.h) embed. */
#ifndef _STRUCT_TIMESPEC
#define _STRUCT_TIMESPEC
struct timespec { long tv_sec; long tv_nsec; };
#endif
/* uapi/linux/time_types.h: the 64-bit timespec that uapi headers embed. */
struct __kernel_timespec { long long tv_sec; long long tv_nsec; };
#endif
