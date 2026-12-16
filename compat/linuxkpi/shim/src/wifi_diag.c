#include "wifi.h"
#include <linux/ieee80211.h>

/* A silent radio looks the same whether the polled ISR never ran, NAPI never polled or the driver delivered
 * nothing; the counters tell those apart in the kernel log. The log keeps 88 characters per entry (the rest is
 * cut) and only 510 entries, so every line stays short and the number of reports is small. */
#define LKPI_DIAG_REPORT_MAX 12
/* Frames are printed in full only for the first few of each class, so a flood of one class (beacons during a scan)
 * cannot hide the frames that matter during a join (auth, assoc, EAPOL) and the klog keeps its boot lines. */
#define LKPI_DIAG_SAMPLE_BYTES 20

enum sample_class { SAMPLE_SCAN, SAMPLE_MGMT, SAMPLE_DATA, SAMPLE_TX, SAMPLE_TX_STATUS, SAMPLE_CLASSES };
static const unsigned int sample_cap[SAMPLE_CLASSES] = { 4, 8, 8, 12, 12 };
static unsigned int sample_used[SAMPLE_CLASSES];
#define ADDR2_OFFSET 10

/* Join target. Management and data frames are sampled only when the AP sent them, and only once a target is set:
 * the auto scan hears strangers' probe requests and data all day, which would use up the sample budget long
 * before the handshake and hide the auth/assoc/EAPOL answers. */
static u8 target_bssid[ETH_ALEN];
static bool have_target;

struct lkpi_diag lkpi_diag;
static void (*driver_hook)(struct ieee80211_hw *hw, unsigned int report);

void lkpi_diag_set_driver_hook(void (*hook)(struct ieee80211_hw *hw, unsigned int report))
{
	driver_hook = hook;
}

/* No memcmp: the host harness links this file without the shim's string.c. */
static bool same_addr(const u8 *a, const u8 *b)
{
	unsigned int i;

	for (i = 0; i < ETH_ALEN; i++)
		if (a[i] != b[i])
			return false;
	return true;
}

/* A new target gets a fresh budget for everything that belongs to the join; a retry against the same AP keeps it so
 * the klog (510 short entries) is not flooded. */
void lkpi_diag_set_target(const u8 *bssid)
{
	enum sample_class class;

	if (have_target && same_addr(target_bssid, bssid))
		return;
	memcpy(target_bssid, bssid, ETH_ALEN);
	have_target = true;
	for (class = SAMPLE_MGMT; class < SAMPLE_CLASSES; class++)
		sample_used[class] = 0;
}

static bool sample_wanted(enum sample_class class, const u8 *frame, size_t len)
{
	if (class == SAMPLE_SCAN)
		return true;
	return have_target && len >= ADDR2_OFFSET + ETH_ALEN && same_addr(frame + ADDR2_OFFSET, target_bssid);
}

static bool sample_take(enum sample_class class)
{
	if (sample_used[class] >= sample_cap[class])
		return false;
	sample_used[class]++;
	return true;
}

static void hex_prefix(char *out, const u8 *frame, size_t len)
{
	static const char digits[] = "0123456789abcdef";
	size_t i, n = len < LKPI_DIAG_SAMPLE_BYTES ? len : LKPI_DIAG_SAMPLE_BYTES;

	for (i = 0; i < n; i++) {
		out[2 * i] = digits[frame[i] >> 4];
		out[2 * i + 1] = digits[frame[i] & 0xf];
	}
	out[2 * n] = 0;
}

/* Counts the frame by 802.11 class and returns the sample class it belongs to, or SAMPLE_CLASSES for control frames
 * (counted only: a scan hears hundreds of ACKs). */
static enum sample_class classify_rx(__le16 fc)
{
	if (ieee80211_is_beacon(fc)) {
		lkpi_diag.frm_beacon++;
		return SAMPLE_SCAN;
	}
	if (ieee80211_is_probe_resp(fc)) {
		lkpi_diag.frm_probe_resp++;
		return SAMPLE_SCAN;
	}
	if (ieee80211_is_mgmt(fc)) {
		lkpi_diag.frm_mgmt_other++;
		return SAMPLE_MGMT;
	}
	if (ieee80211_is_ctl(fc)) {
		lkpi_diag.frm_ctrl++;
		return SAMPLE_CLASSES;
	}
	lkpi_diag.frm_data++;
	return SAMPLE_DATA;
}

/* Tells "no frames" from "frames that are not beacons" from "beacons the stack cannot parse" when a scan finds no
 * networks, and shows the join handshake. Runs on the RX path before the frame is freed, so the rx status is still
 * valid. */
void lkpi_diag_note_rx_frame(const u8 *frame, size_t len, const struct ieee80211_rx_status *status)
{
	char hex[LKPI_DIAG_SAMPLE_BYTES * 2 + 1];
	enum sample_class class;
	__le16 fc;

	if (len < sizeof(fc)) {
		lkpi_diag.frm_short++;
		return;
	}
	memcpy(&fc, frame, sizeof(fc));
	class = classify_rx(fc);
	if (class == SAMPLE_CLASSES || !sample_wanted(class, frame, len) || !sample_take(class))
		return;
	hex_prefix(hex, frame, len);
	_printk("lkpi: rxf %c len=%u f=%u sg=%d fl=0x%x %s\n", class == SAMPLE_SCAN ? 'b' : class == SAMPLE_MGMT ? 'm' : 'd',
		(unsigned int)len, (unsigned int)status->freq, (int)status->signal, (unsigned int)status->flag, hex);
}

/* Frames the OS stack hands to the radio: auth, assoc, EAPOL, DHCP. rc is what the driver's tx op returned. */
void lkpi_diag_note_tx_frame(const u8 *frame, size_t len, int rc)
{
	char hex[LKPI_DIAG_SAMPLE_BYTES * 2 + 1];

	lkpi_diag.tx_sent++;
	if (rc)
		lkpi_diag.tx_rc_fail++;
	if (!sample_take(SAMPLE_TX))
		return;
	hex_prefix(hex, frame, len);
	_printk("lkpi: txf rc=%d len=%u %s\n", rc, (unsigned int)len, hex);
}

/* Completion of a frame sent earlier: acked or not (a missing ACK on auth means the AP never heard us). */
void lkpi_diag_note_tx_status(const u8 *frame, size_t len, bool acked)
{
	char hex[LKPI_DIAG_SAMPLE_BYTES * 2 + 1];

	if (acked)
		lkpi_diag.tx_acked++;
	else
		lkpi_diag.tx_nack++;
	if (!sample_take(SAMPLE_TX_STATUS))
		return;
	hex_prefix(hex, frame, len < 12 ? len : 12);
	_printk("lkpi: txs ack=%d len=%u %s\n", (int)acked, (unsigned int)len, hex);
}

/* A data frame the radio repeated, or never got acknowledged, is invisible to TCP and to the counters above: the
 * retransmission just looks like a slow link. A summary line each time the completion count doubles (16, 32, 64, ...)
 * keeps the counters visible for the whole uptime inside the klog's 510 entries; the first big frames that were
 * repeated or lost are listed with the rate the radio used. */
#define LKPI_DIAG_BIG_FRAME 1000
#define LKPI_DIAG_DATA_LINE_FIRST 16
#define LKPI_DIAG_BAD_LINE_MAX 8

static bool is_power_of_two(u32 n)
{
	return n && !(n & (n - 1));
}

void lkpi_diag_note_tx_data(struct sk_buff *skb, bool acked)
{
	static unsigned int bad_lines;
	const struct ieee80211_hdr *hdr = (const struct ieee80211_hdr *)skb->data;
	const struct ieee80211_tx_rate *rate = &IEEE80211_SKB_CB(skb)->status.rates[0];
	bool retried = rate->count > 1;
	bool big = skb->len >= LKPI_DIAG_BIG_FRAME;

	if (skb->len < sizeof(struct ieee80211_hdr_3addr) || !ieee80211_is_data(hdr->frame_control))
		return;
	lkpi_diag.txd_all++;
	lkpi_diag.txd_retried += retried;
	lkpi_diag.txd_failed += !acked;
	lkpi_diag.txd_big += big;
	lkpi_diag.txd_big_retried += big && retried;
	lkpi_diag.txd_big_failed += big && !acked;
	if (big && (retried || !acked) && bad_lines < LKPI_DIAG_BAD_LINE_MAX) {
		bad_lines++;
		_printk("lkpi: txd bad len=%u ack=%d cnt=%u rate=%d fl=0x%x\n", (unsigned int)skb->len, (int)acked,
			(unsigned int)rate->count, (int)rate->idx, (unsigned int)rate->flags);
	}
	if (lkpi_diag.txd_all < LKPI_DIAG_DATA_LINE_FIRST || !is_power_of_two(lkpi_diag.txd_all))
		return;
	_printk("lkpi: txd n=%u rt=%u fl=%u big=%u/%u/%u q=%u\n", lkpi_diag.txd_all, lkpi_diag.txd_retried,
		lkpi_diag.txd_failed, lkpi_diag.txd_big, lkpi_diag.txd_big_retried, lkpi_diag.txd_big_failed,
		lkpi_diag.txq_depth_max);
}

void lkpi_diag_note_txq_depth(u32 depth)
{
	if (depth > lkpi_diag.txq_depth_max)
		lkpi_diag.txq_depth_max = depth;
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
		(unsigned int)w->state.iface, (unsigned int)w->state.scanning, lkpi_irq_stats.polls, lkpi_irq_stats.handler, lkpi_irq_stats.thread);
	_printk("lkpi: diag #%u napi run=%u poll=%u work=%u clkbad=%u\n", n, d->napi_runs, d->napi_polls, d->napi_work,
		lkpi_clock_invalid);
	_printk("lkpi: diag #%u rx up=%u q=%u drop=%u take=%u got=%u\n", n, d->rx_up, d->rx_queued, d->rx_dropped,
		d->rx_take, d->rx_got);
	_printk("lkpi: diag #%u frm bcn=%u prb=%u mgmt=%u ctl=%u data=%u short=%u cpf=%u\n", n, d->frm_beacon,
		d->frm_probe_resp, d->frm_mgmt_other, d->frm_ctrl, d->frm_data, d->frm_short, d->rx_copy_fail);
	_printk("lkpi: diag #%u tx sent=%u rcfail=%u ack=%u nack=%u\n", n, d->tx_sent, d->tx_rc_fail, d->tx_acked,
		d->tx_nack);
	_printk("lkpi: diag #%u scan n=%u rc=%d ch=%u done=%u abort=%u\n", n, d->scan_start, d->scan_rc,
		d->scan_channels, d->scan_done, d->scan_aborted);
	if (driver_hook)
		driver_hook(hw, n);
}
