// SPDX-License-Identifier: GPL-2.0-only
/* Linux calls rtw89_set_channel() before a scan whenever the radio leaves idle power save (rtw89_leave_ips). The shim
 * never idles the radio, so nothing configured the BB/RF/MAC channel state before the first scan and the scan ran on
 * the bare power-on tables. Built against the pinned driver tree (rtwmod.sh). */
#include "core.h"
#include "rtw_scan.h"

void lkpi_wifi_set_scan_prepare_hook(void (*hook)(struct ieee80211_hw *hw));

static void rtw_scan_prepare(struct ieee80211_hw *hw)
{
	struct rtw89_dev *rtwdev = hw->priv;

	mutex_lock(&rtwdev->mutex);
	rtw89_set_channel(rtwdev);
	mutex_unlock(&rtwdev->mutex);
}

void rtw_scan_install(void)
{
	lkpi_wifi_set_scan_prepare_hook(rtw_scan_prepare);
}
