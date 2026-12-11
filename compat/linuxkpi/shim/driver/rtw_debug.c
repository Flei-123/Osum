// SPDX-License-Identifier: GPL-2.0-only
/* Sink for rtw89_debug(): the driver compiles its debug messages out unless CONFIG_RTW89_DEBUGMSG is set
 * (osum/kconfig_rtw89.h). Only the classes that explain a silent scan are kept. The kernel log has 510 entries of
 * 88 characters, so each class gets a fixed line budget and the boot messages survive. */
#include "core.h"
#include "debug.h"

#define RTW_DEBUG_LINE 84

struct debug_class {
	unsigned int mask;
	unsigned int left;
};

/* HW_SCAN: firmware channel notifications; FW: command acks, failed offloads, antenna/NSS capabilities;
 * the rest: rare events (error recovery, regulatory, unexpected frames). */
static struct debug_class classes[] = {
	{ RTW89_DBG_HW_SCAN, 80 },
	{ RTW89_DBG_FW, 50 },
	{ RTW89_DBG_UNEXP | RTW89_DBG_SER | RTW89_DBG_STATE | RTW89_DBG_REGD | RTW89_DBG_HCI, 40 },
};

unsigned int rtw89_debug_mask = RTW89_DBG_HW_SCAN | RTW89_DBG_FW | RTW89_DBG_UNEXP | RTW89_DBG_SER |
				RTW89_DBG_STATE | RTW89_DBG_REGD | RTW89_DBG_HCI;

void rtw89_debug(struct rtw89_dev *rtwdev, enum rtw89_debug_mask mask, const char *fmt, ...)
{
	char line[RTW_DEBUG_LINE];
	va_list args;
	size_t len;
	unsigned int i;

	for (i = 0; i < sizeof(classes) / sizeof(classes[0]); i++) {
		if (!(classes[i].mask & mask))
			continue;
		if (!classes[i].left)
			return;
		classes[i].left--;
		va_start(args, fmt);
		vsnprintf(line, sizeof(line), fmt, args);
		va_end(args);
		len = strlen(line);
		if (len && line[len - 1] == '\n')
			line[len - 1] = '\0';
		_printk("lkpi: %s\n", line);
		return;
	}
}
