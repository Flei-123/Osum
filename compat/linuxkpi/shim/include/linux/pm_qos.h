/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PM_QOS_H
#define LKPI_LINUX_PM_QOS_H
#include <linux/pm.h>
/* Requests are recorded nowhere: there is no cpuidle governor behind them (measured gap: the cpu_latency_qos_* functions). */
#define PM_QOS_DEFAULT_VALUE (-1)
struct pm_qos_request { int value; };
void cpu_latency_qos_add_request(struct pm_qos_request *req, s32 value);
void cpu_latency_qos_update_request(struct pm_qos_request *req, s32 new_value);
void cpu_latency_qos_remove_request(struct pm_qos_request *req);
bool cpu_latency_qos_request_active(struct pm_qos_request *req);
#endif
