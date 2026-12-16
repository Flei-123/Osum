/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_UTSNAME_H
#define LKPI_LINUX_UTSNAME_H
#include <linux/types.h>
#define __NEW_UTS_LEN 64
/* uapi/linux/utsname.h layout: the strings a crash dump header prints. */
struct new_utsname {
	char sysname[__NEW_UTS_LEN + 1];
	char nodename[__NEW_UTS_LEN + 1];
	char release[__NEW_UTS_LEN + 1];
	char version[__NEW_UTS_LEN + 1];
	char machine[__NEW_UTS_LEN + 1];
	char domainname[__NEW_UTS_LEN + 1];
};
struct new_utsname *init_utsname(void);
#endif
