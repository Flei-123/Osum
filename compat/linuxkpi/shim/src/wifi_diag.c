#include "wifi.h"

/* A silent radio looks the same whether the polled ISR never ran, NAPI never polled or the driver delivered
 * nothing; the counters tell those apart in the kernel log. */
#define LKPI_DIAG_REPORT_MAX 40

struct lkpi_diag lkpi_diag;
static void (*driver_hook)(struct ieee80211_hw *hw);

void lkpi_diag_set_driver_hook(void (*hook)(struct ieee80211_hw *hw))
{
	driver_hook = hook;
}

/* Bounded on purpose: every report is several log lines and the ring must keep the boot messages. */
void lkpi_diag_report(struct ieee80211_hw *hw, const char *event)
{
	static unsigned int reports;
	const struct lkpi_diag *d = &lkpi_diag;
	/* container_of instead of lkpi_wifi_of(): the runtime host test links this file without wifi_hw.c. */
	const struct lkpi_wifi_hw *w = container_of(hw, struct lkpi_wifi_hw, hw);

	if (reports >= LKPI_DIAG_REPORT_MAX)
		return;
	reports++;
	_printk("lkpi: diag %s started=%u iface=%u scanning=%u irq polls=%u handler=%u thread=%u napi runs=%u polls=%u work=%u\n",
		event, (unsigned int)w->state.started, (unsigned int)w->state.iface, (unsigned int)w->state.scanning,
		d->irq_polls, d->irq_handler, d->irq_thread, d->napi_runs, d->napi_polls, d->napi_work);
	_printk("lkpi: diag %s rx up=%u queued=%u dropped=%u take=%u got=%u scan start=%u rc=%d channels=%u done=%u aborted=%u\n",
		event, d->rx_up, d->rx_queued, d->rx_dropped, d->rx_take, d->rx_got, d->scan_start, d->scan_rc,
		d->scan_channels, d->scan_done, d->scan_aborted);
	if (driver_hook)
		driver_hook(hw);
}
