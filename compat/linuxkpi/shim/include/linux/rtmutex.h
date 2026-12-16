/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_RTMUTEX_H
#define LKPI_LINUX_RTMUTEX_H
#include <linux/mutex.h>
/* ww_mutex.h names the RT base only when CONFIG_PREEMPT_RT is on; the shim never builds that, so the type is just present. */
struct rt_mutex_base { int locked; };
struct rt_mutex { struct rt_mutex_base rtmutex; };
#endif
