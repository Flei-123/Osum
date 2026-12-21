/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PM_QOS_H
#define LKPI_LINUX_PM_QOS_H
#include <linux/pm.h>
/* A request is only recorded in the caller's struct: there is no cpuidle governor behind it. */
#define PM_QOS_DEFAULT_VALUE (-1)
struct pm_qos_request { s32 value; bool active; };
void cpu_latency_qos_add_request(struct pm_qos_request *req, s32 value);
void cpu_latency_qos_update_request(struct pm_qos_request *req, s32 new_value);
void cpu_latency_qos_remove_request(struct pm_qos_request *req);
bool cpu_latency_qos_request_active(struct pm_qos_request *req);
#endif
