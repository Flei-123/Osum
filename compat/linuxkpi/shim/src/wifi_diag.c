#include "wifi.h"

/* A silent radio looks the same whether the polled ISR never ran, NAPI never polled or the driver delivered
 * nothing; the counters tell those apart in the kernel log. The log keeps 88 characters per entry (the rest is
 * cut) and only 510 entries, so every line stays short and the number of reports is small. */
#define LKPI_DIAG_REPORT_MAX 12

struct lkpi_diag lkpi_diag;
static void (*driver_hook)(struct ieee80211_hw *hw, unsigned int report);

void lkpi_diag_set_driver_hook(void (*hook)(struct ieee80211_hw *hw, unsigned int report))
{
	driver_hook = hook;
}

void lkpi_diag_report(struct ieee80211_hw *hw, const char *event)
{
	static unsigned int reports;
	const struct lkpi_diag *d = &lkpi_diag;
	/* container_of instead of lkpi_wifi_of(): the runtime host test links this file without wifi_hw.c. */
	const struct lkpi_wifi_hw *w = container_of(hw, struct lkpi_wifi_hw, hw);
	unsigned int n;

	if (reports >= LKPI_DIAG_REPORT_MAX)
		return;
	n = ++reports;
	_printk("lkpi: diag #%u %s st=%u if=%u sc=%u irq p=%u h=%u t=%u\n", n, event, (unsigned int)w->state.started,
		(unsigned int)w->state.iface, (unsigned int)w->state.scanning, d->irq_polls, d->irq_handler, d->irq_thread);
	_printk("lkpi: diag #%u napi run=%u poll=%u work=%u\n", n, d->napi_runs, d->napi_polls, d->napi_work);
	_printk("lkpi: diag #%u rx up=%u q=%u drop=%u take=%u got=%u\n", n, d->rx_up, d->rx_queued, d->rx_dropped,
		d->rx_take, d->rx_got);
	_printk("lkpi: diag #%u scan n=%u rc=%d ch=%u done=%u abort=%u\n", n, d->scan_start, d->scan_rc,
		d->scan_channels, d->scan_done, d->scan_aborted);
	if (driver_hook)
		driver_hook(hw, n);
}
