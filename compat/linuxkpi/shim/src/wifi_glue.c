#include "wifi.h"
#include <osum/osum_if.h>

#define GLUE_RX_MAX 64
#define GLUE_SCAN_IDLE 0
#define GLUE_SCAN_RUNNING 1
#define GLUE_SCAN_DONE 2
#define GLUE_SCAN_ABORTED 3
#define GLUE_RSSI_DEFAULT (-55LL)
/* The tag also tells the kernel how long the ops table is: this value = it ends with perm_addr. */
#define GLUE_TAG 0x6c6b776aULL
#define GLUE_DIAG_TICK_NS (2ULL * NSEC_PER_SEC)

struct glue {
	struct ieee80211_hw *hw;
	struct sk_buff_head rx;
	void (*poll)(struct ieee80211_hw *hw);
	u32 scan;
	u32 rx_dropped;
	u32 tx_failed;
	u32 losses;
	u32 restarts;
	u32 last_rx_decrypted;
	long long signal;
};

static struct glue *glue;

static void up_rx(void *ctx, struct sk_buff *skb)
{
	struct glue *g = ctx;

	if (skb_queue_len(&g->rx) >= GLUE_RX_MAX) {
		g->rx_dropped++;
		lkpi_diag.rx_dropped++;
		kfree_skb(skb);
		return;
	}
	lkpi_diag.rx_queued++;
	__skb_queue_tail(&g->rx, skb);
}

static void up_tx_status(void *ctx, struct sk_buff *skb, bool acked)
{
	struct glue *g = ctx;

	lkpi_diag_note_tx_status(skb->data, skb->len, acked);
	lkpi_diag_note_tx_data(skb, acked);
	if (!acked)
		g->tx_failed++;
	kfree_skb(skb);
}

static void up_scan_done(void *ctx, bool aborted)
{
	struct glue *g = ctx;

	g->scan = aborted ? GLUE_SCAN_ABORTED : GLUE_SCAN_DONE;
	lkpi_diag.scan_done++;
	if (aborted)
		lkpi_diag.scan_aborted++;
	lkpi_diag_report(g->hw, aborted ? "scan-abort" : "scan-done");
}

static void up_loss(void *ctx)
{
	((struct glue *)ctx)->losses++;
}

static void up_restart(void *ctx)
{
	((struct glue *)ctx)->restarts++;
}

static const struct lkpi80211_upcalls upcalls = {
	.rx = up_rx,
	.tx_status = up_tx_status,
	.scan_done = up_scan_done,
	.beacon_loss = up_loss,
	.connection_loss = up_loss,
	.restart = up_restart,
};

static long long glue_tx(u64 frame, u64 len)
{
	struct sk_buff *skb;
	int rc;

	if (!glue || !len)
		return -1;
	skb = alloc_skb(len, GFP_KERNEL);
	if (!skb)
		return -1;
	memcpy(skb_put(skb, len), (const void *)frame, len);
	rc = lkpi80211_tx(glue->hw, skb);
	lkpi_diag_note_tx_frame((const u8 *)frame, len, rc);
	if (rc) {
		kfree_skb(skb);
		return rc;
	}
	return len;
}

static void note_signal(struct sk_buff *skb)
{
	const struct ieee80211_rx_status *status = IEEE80211_SKB_RXCB(skb);

	glue->signal = status->flag & RX_FLAG_NO_SIGNAL_VAL ? GLUE_RSSI_DEFAULT : status->signal;
}

/* While a scan runs, repeat the counter report so the log shows whether anything moves during the scan. */
static void diag_tick(void)
{
	static u64 next_ns;
	u64 now = lkpi_time_ns();

	if (glue->scan != GLUE_SCAN_RUNNING || now < next_ns)
		return;
	next_ns = now + GLUE_DIAG_TICK_NS;
	lkpi_diag_report(glue->hw, "scan-tick");
}

static long long glue_rx_take(u64 dst, u64 room)
{
	struct sk_buff *skb;
	long long len;
	bool decrypted = false;

	if (!glue)
		return -1;
	glue->last_rx_decrypted = 0;
	lkpi_diag.rx_take++;
	diag_tick();
	lkpi80211_restart_service(glue->hw);
	lkpi_time_tick();
	lkpi_irq_poll();
	lkpi_napi_run();
	if (!skb_queue_len(&glue->rx) && glue->poll)
		glue->poll(glue->hw);
	skb = __skb_dequeue(&glue->rx);
	if (!skb)
		return 0;
	note_signal(skb);
	if (__skb_linearize(skb)) {
		glue->rx_dropped++;
		kfree_skb(skb);
		return 0;
	}
	len = lkpi80211_rx_copy(skb, (void *)dst, (size_t)room, &decrypted);
	if (len > 0) {
		lkpi_diag_note_rx_frame((const u8 *)dst, (size_t)len, IEEE80211_SKB_RXCB(skb));
		lkpi80211_note_ap_frame(glue->hw, (const u8 *)dst, (size_t)len);
	}
	kfree_skb(skb);
	if (len < 0) {
		glue->rx_dropped++;
		lkpi_diag.rx_copy_fail++;
		return 0;
	}
	glue->last_rx_decrypted = decrypted ? 1 : 0;
	lkpi_diag.rx_got++;
	return len;
}

static long long glue_set_channel(u64 channel, u64 band)
{
	(void)band;
	if (!glue)
		return -1;
	lkpi_wifi_of(glue->hw)->join_channel = channel;
	return 0;
}

static long long glue_op(u64 op, u64 arg)
{
	int rc;

	if (!glue)
		return LKPI80211_EPROTO;
	rc = lkpi80211_op(glue->hw, (u32)op, arg);
	if (rc) {
		_printk("lkpi: wifi op %u failed (%d)\n", (unsigned int)op, rc);
		return rc;
	}
	if (op == MACPLAN_OP_HW_SCAN)
		glue->scan = GLUE_SCAN_RUNNING;
	if (op == MACPLAN_OP_CANCEL_HW_SCAN)
		glue->scan = GLUE_SCAN_IDLE;
	return 0;
}

static long long glue_bssid_set(u64 addr)
{
	if (!glue)
		return -1;
	lkpi80211_set_bssid(glue->hw, (const u8 *)addr);
	return 0;
}

static long long glue_addr_set(u64 addr)
{
	if (!glue)
		return -1;
	memcpy(lkpi_wifi_of(glue->hw)->vif.vif.addr, (const void *)addr, ETH_ALEN);
	memcpy(lkpi_wifi_of(glue->hw)->vif.vif.bss_conf.addr, (const void *)addr, ETH_ALEN);
	return 0;
}

/*
 * The card's own address (SET_IEEE80211_PERM_ADDR), octet 0 in the low bits; 0 = the driver set none.
 * Every station needs its own: the access point and the RADIUS server tell clients apart by it.
 */
static long long glue_perm_addr(void)
{
	long long packed = 0;
	const u8 *addr;
	int i;

	if (!glue)
		return 0;
	addr = glue->hw->wiphy->perm_addr;
	if (!is_valid_ether_addr(addr))
		return 0;
	for (i = ETH_ALEN - 1; i >= 0; i--)
		packed = packed << 8 | addr[i];
	return packed;
}

static long long glue_aid_set(u64 aid)
{
	if (!glue)
		return -1;
	lkpi_wifi_of(glue->hw)->vif.vif.cfg.aid = aid;
	return 0;
}

static long long glue_scan_state(void)
{
	return glue ? glue->scan : GLUE_SCAN_IDLE;
}

static long long glue_rssi(void)
{
	return glue ? glue->signal : GLUE_RSSI_DEFAULT;
}

static long long glue_key_data(u64 meta, u64 ptr)
{
	bool pairwise = (meta & 1ULL) != 0;
	u8 keyidx = (u8)((meta >> 8) & 0xFFULL);
	u8 len = (u8)((meta >> 16) & 0xFFULL);

	if (!glue)
		return -1;
	return lkpi80211_stage_key(glue->hw, pairwise, keyidx, (const u8 *)ptr, len);
}

static long long glue_rx_decrypted(void)
{
	return glue ? glue->last_rx_decrypted : 0;
}

static const struct osum_wifi_ops table = {
	.ready = 1,
	.tx = (u64)glue_tx,
	.rx_take = (u64)glue_rx_take,
	.set_channel = (u64)glue_set_channel,
	.op = (u64)glue_op,
	.bssid_set = (u64)glue_bssid_set,
	.addr_set = (u64)glue_addr_set,
	.aid_set = (u64)glue_aid_set,
	.scan_state = (u64)glue_scan_state,
	.rssi = (u64)glue_rssi,
	.key_data = (u64)glue_key_data,
	.rx_decrypted = (u64)glue_rx_decrypted,
	.tag = GLUE_TAG,
	.perm_addr = (u64)glue_perm_addr,
};

int lkpi_wifi_glue_attach(struct ieee80211_hw *hw, void (*poll)(struct ieee80211_hw *hw))
{
	if (glue)
		return LKPI80211_EINVAL;
	glue = kzalloc(sizeof(*glue), GFP_KERNEL);
	if (!glue)
		return LKPI80211_EINVAL;
	glue->hw = hw;
	glue->poll = poll;
	glue->signal = GLUE_RSSI_DEFAULT;
	skb_queue_head_init(&glue->rx);
	lkpi80211_set_upcalls(hw, &upcalls, glue);
	if (!k_wifi_register(&table)) {
		kfree(glue);
		glue = NULL;
		return LKPI80211_EINVAL;
	}
	return 0;
}

void lkpi_wifi_glue_detach(void)
{
	static const struct lkpi80211_upcalls no_upcalls;
	struct sk_buff *skb;

	if (!glue)
		return;
	k_wifi_unregister(GLUE_TAG);
	/* The driver's own exit still reports scan/rx events; they must not reach the glue freed below. */
	lkpi80211_set_upcalls(glue->hw, &no_upcalls, NULL);
	while ((skb = __skb_dequeue(&glue->rx)))
		kfree_skb(skb);
	kfree(glue);
	glue = NULL;
}

int lkpi_wifi_glue_attach_when_ready(unsigned int rounds)
{
	struct ieee80211_hw *hw;

	while (rounds--) {
		hw = lkpi_wifi_registered_hw();
		if (hw)
			return lkpi_wifi_glue_attach(hw, NULL);
		if (lkpi_driver_released())
			return LKPI80211_EPROTO;
		lkpi_time_sleep_ns(LKPI_NS_PER_JIFFY);
		lkpi_irq_poll();
		lkpi_napi_run();
	}
	return LKPI80211_EPROTO;
}
