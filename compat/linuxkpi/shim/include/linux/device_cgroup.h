/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_DEVICE_CGROUP_H
#define LKPI_LINUX_DEVICE_CGROUP_H
/* No cgroups: every device access is allowed. */
static inline int devcgroup_check_permission(short type, u32 major, u32 minor, short access) { (void)type; (void)major; (void)minor; (void)access; return 0; }
#endif
