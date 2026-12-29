#include <osum/lkpi80211.h>
#include <osum/macplan_ops.h>
#include <linux/ieee80211.h>
#include "lkpi_common.h"
#include "wifi_wiphy_lock_stub.h"

#define LOG_MAX 64
#define EDCA_ALL_ACS ((1u << IEEE80211_NUM_ACS) - 1)
#define LINE_MAX_BYTES 1024
#define SYS_READ 0
#define SYS_WRITE 1
#define SYS_EXIT 60
#define MAX_TOKENS 40
#define FRAME_BYTES 64
/* 802.11 FCS; the same value as LKPI_WIFI_FCS_LEN inside the shim, which this harness does not include. */
#define FCS_BYTES 4
#define HEADROOM 32
#define EV_SCAN_DONE 3
#define CCK_MANDATORY_RATES 0x0F
#define FILTER_COOKIE 0xC0FFEE
#define FILTER_UNHANDLED_BIT (1u << 31)
#define SKB_HELD_MAX 1200
#define SKB_EXTRA_TRIES 16
#define SKB_OVERSIZE_BYTES 65536
#define PRIV_OVERSIZE_BYTES (4 * 1024 * 1024)
#define PREPARE_DURATION_MS 77

/* Shim internals under test (wifi_diag.c); wifi.h itself is not included by this harness. */
void lkpi_diag_note_rx_frame(const u8 *frame, size_t len, const struct ieee80211_rx_status *status);
void lkpi_diag_set_target(const u8 *bssid);

struct log_entry {
	u32 op;
	u64 arg;
};

struct fake {
	struct log_entry log[LOG_MAX];
	u32 count;
	u32 sta_state;
	u32 keys_pairwise;
	u32 keys_group;
	u32 contract_errors;
	u32 tx_calls;
	u32 vif_assoc_wrong;
	u32 edca_acs;
	u32 peer_rates;
	u32 peer_nss;
	/* What the driver sees when the station enters ASSOC (after the AP's frames were noted). */
	u32 assoc_rates;
	u32 assoc_nss;
	u32 assoc_ht;
	u32 assoc_vht;
	u32 assoc_bw;
	u32 assoc_smps;
	u8 assoc_mask0;
	u8 assoc_mask2;
	u32 legacy_bss_calls;
	u32 legacy_joined;
	u32 legacy_left;
	u32 mc_prepared;
	u32 mc_configured;
	u32 sta_dirty;
	u32 txq_dirty;
	u32 chanctx_dirty;
	u32 scan_channels;
	u32 scan_5ghz;
	u32 scan_disabled;
	u32 scan_duration;
	u8 last_ptk[16];
	u8 last_gtk[16];
	s8 last_ptk_idx;
	s8 last_gtk_idx;
	s8 last_key_link;
	u8 last_key_iv;
	u8 last_key_icv;
	bool assigned;
	/* Restart contract of iwlmvm: the driver flags the restart itself, start cleans up what the iterators show it,
	 * reconfig_complete ends it. */
	bool restart_requested;
	bool in_restart;
	bool iface_added;
	u32 cleanup_ifaces;
	u32 cleanup_stas;
	u32 reconfig_done;
	u32 ticks_at_start;
	u32 found_vif;
	int fail_op;
	int fail_rc;
};

static struct fake fake;
static struct ieee80211_vif *seen_vif;
static u32 rx_len_seen, rx_seen, tx_acked, tx_dropped, scan_done_seen, beacon_loss_seen, conn_loss_seen, restart_seen;
/* Sample lines ("lkpi: rxf ...") the shim diagnostics printed. */
static u32 rxf_lines;
static u32 prepare_calls, prepare_at_scan;

static long sys3(long nr, long a, long b, long c)
{
	long ret;

	__asm__ volatile("syscall" : "=a"(ret) : "0"(nr), "D"(a), "S"(b), "d"(c) : "rcx", "r11", "memory");
	return ret;
}

static void out(const char *s)
{
	u32 n = 0;

	while (s[n])
		n++;
	sys3(SYS_WRITE, 1, (long)s, n);
}

static void out_num(const char *label, u64 v)
{
	char buf[32];
	int i = 31;

	buf[i] = 0;
	if (!v)
		buf[--i] = '0';
	while (v) {
		buf[--i] = '0' + v % 10;
		v /= 10;
	}
	out(label);
	out(buf + i);
	out("\n");
}

/* irq.c is not linked here; wifi_diag.c prints its counters. */
struct lkpi_irq_stats lkpi_irq_stats;
unsigned int lkpi_clock_invalid;

/* Stands in for the work scheduler (sched.c is not linked here): the depth the shim holds around every driver op. */
static unsigned int work_hold_depth;

/* Stands in for the time tick (time.c is not linked here), which runs the work items that are due. */
static unsigned int time_ticks;

void lkpi_time_tick(void)
{
	time_ticks++;
}

void lkpi_work_hold(void)
{
	work_hold_depth++;
}

void lkpi_work_release(void)
{
	work_hold_depth--;
}

static void record(u32 op, u64 arg)
{
	/* A work item must not start while an op waits for the firmware (hcmd re-entrancy). */
	if (!work_hold_depth)
		fake.contract_errors++;
	if (fake.count < LOG_MAX) {
		fake.log[fake.count].op = op;
		fake.log[fake.count].arg = arg;
	}
	fake.count++;
}

static int op_fails(u32 op)
{
	return fake.fail_op == (int)op ? fake.fail_rc : 0;
}

static void f_cleanup_vif(void *data, u8 *mac, struct ieee80211_vif *vif)
{
	fake.cleanup_ifaces++;
	fake.iface_added = false;
}

static void f_cleanup_sta(void *data, struct ieee80211_sta *sta)
{
	fake.cleanup_stas++;
	fake.sta_state = IEEE80211_STA_NOTEXIST;
}

/* What iwlmvm does in start after a firmware error (iwl_mvm_restart_cleanup): the new firmware knows nothing, so the
 * driver resets the interface and the station that the iterators show it. */
static void restart_cleanup(struct ieee80211_hw *hw)
{
	fake.restart_requested = false;
	fake.in_restart = true;
	ieee80211_iterate_interfaces(hw, 0, f_cleanup_vif, NULL);
	ieee80211_iterate_stations_atomic(hw, f_cleanup_sta, NULL);
	fake.assigned = false;
	fake.keys_pairwise = 0;
	fake.keys_group = 0;
}

static int f_start(struct ieee80211_hw *hw)
{
	int rc = op_fails(MACPLAN_OP_START);

	record(MACPLAN_OP_START, 0);
	fake.ticks_at_start = time_ticks;
	if (fake.restart_requested)
		restart_cleanup(hw);
	if (rc)
		fake.in_restart = false;
	return rc;
}

static void f_reconfig_complete(struct ieee80211_hw *hw, enum ieee80211_reconfig_type type)
{
	if (type != IEEE80211_RECONFIG_TYPE_RESTART || !fake.in_restart || !work_hold_depth)
		fake.contract_errors++;
	fake.in_restart = false;
	fake.reconfig_done++;
}

static void f_stop(struct ieee80211_hw *hw, bool suspend)
{
	record(MACPLAN_OP_STOP, 0);
}

static void f_find_vif(void *data, u8 *mac, struct ieee80211_vif *vif)
{
	if (vif == data)
		fake.found_vif++;
}

static int f_add_interface(struct ieee80211_hw *hw, struct ieee80211_vif *vif)
{
	/* iwl_mvm_mac_ctxt_allocate_resources: a restart expects to find the vif being added, a first add must not. */
	fake.found_vif = 0;
	ieee80211_iterate_interfaces(hw, 0, f_find_vif, vif);
	if (fake.found_vif != (fake.in_restart ? 1u : 0u))
		fake.contract_errors++;
	seen_vif = vif;
	fake.edca_acs = 0;
	fake.mc_prepared = 0;
	fake.mc_configured = 0;
	if (fake.iface_added)
		fake.contract_errors++;
	fake.iface_added = true;
	record(MACPLAN_OP_ADD_INTERFACE, 0);
	return 0;
}

static u64 f_prepare_multicast(struct ieee80211_hw *hw, struct netdev_hw_addr_list *mc_list)
{
	fake.mc_prepared++;
	return FILTER_COOKIE;
}

static void f_configure_filter(struct ieee80211_hw *hw, unsigned int changed_flags, unsigned int *total_flags,
			       u64 multicast)
{
	if (fake.mc_prepared != fake.mc_configured + 1 || multicast != FILTER_COOKIE ||
	    !(*total_flags & FILTER_UNHANDLED_BIT) || !(changed_flags & FIF_ALLMULTI) || !(*total_flags & FIF_ALLMULTI))
		fake.contract_errors++;
	fake.mc_configured++;
	*total_flags = 0;
}

static void f_remove_interface(struct ieee80211_hw *hw, struct ieee80211_vif *vif)
{
	fake.iface_added = false;
	record(MACPLAN_OP_REMOVE_INTERFACE, 0);
}

static int f_hw_scan(struct ieee80211_hw *hw, struct ieee80211_vif *vif, struct ieee80211_scan_request *req)
{
	u32 i;

	fake.scan_channels = req->req.n_channels;
	fake.scan_5ghz = 0;
	fake.scan_disabled = 0;
	for (i = 0; i < req->req.n_channels; i++) {
		if (req->req.channels[i]->band == NL80211_BAND_5GHZ)
			fake.scan_5ghz++;
		if (req->req.channels[i]->flags & IEEE80211_CHAN_DISABLED)
			fake.scan_disabled++;
	}
	prepare_at_scan = prepare_calls;
	fake.scan_duration = req->req.duration;
	record(MACPLAN_OP_HW_SCAN, 0);
	return 0;
}

static void f_scan_prepare(struct ieee80211_hw *hw, struct ieee80211_scan_request *req)
{
	prepare_calls++;
	req->req.duration = PREPARE_DURATION_MS;
}

static void f_cancel_hw_scan(struct ieee80211_hw *hw, struct ieee80211_vif *vif)
{
	record(MACPLAN_OP_CANCEL_HW_SCAN, 0);
}

static int f_add_chanctx(struct ieee80211_hw *hw, struct ieee80211_chanctx_conf *ctx)
{
	if (hw->chanctx_data_size) {
		if (ctx->drv_priv[0] != 0)
			fake.chanctx_dirty++;
		ctx->drv_priv[0] = 0x3C;
	}
	record(MACPLAN_OP_ADD_CHANCTX, 0);
	return 0;
}

static void f_remove_chanctx(struct ieee80211_hw *hw, struct ieee80211_chanctx_conf *ctx)
{
	record(MACPLAN_OP_REMOVE_CHANCTX, 0);
}

static int f_assign(struct ieee80211_hw *hw, struct ieee80211_vif *vif, struct ieee80211_bss_conf *conf,
		    struct ieee80211_chanctx_conf *ctx)
{
	if (fake.edca_acs != EDCA_ALL_ACS || !conf->beacon_int)
		fake.contract_errors++;
	fake.assigned = true;
	record(MACPLAN_OP_ASSIGN_VIF_CHANCTX, 0);
	return 0;
}

static void f_unassign(struct ieee80211_hw *hw, struct ieee80211_vif *vif, struct ieee80211_bss_conf *conf,
		       struct ieee80211_chanctx_conf *ctx)
{
	fake.assigned = false;
	record(MACPLAN_OP_UNASSIGN_VIF_CHANCTX, 0);
}

static int f_sta_state(struct ieee80211_hw *hw, struct ieee80211_vif *vif, struct ieee80211_sta *sta,
		       enum ieee80211_sta_state old_state, enum ieee80211_sta_state new_state)
{
	if (old_state != fake.sta_state || (new_state != old_state + 1 && new_state + 1 != old_state))
		fake.contract_errors++;
	if (old_state == IEEE80211_STA_NOTEXIST) {
		if (hw->sta_data_size) {
			if (sta->drv_priv[0] != 0)
				fake.sta_dirty++;
			sta->drv_priv[0] = 0x5A;
		}
		if (hw->txq_data_size && sta->txq[0]) {
			if (sta->txq[0]->drv_priv[0] != 0)
				fake.txq_dirty++;
			sta->txq[0]->drv_priv[0] = 0x5A;
		}
		fake.peer_rates = sta->deflink.supp_rates[NL80211_BAND_2GHZ];
		fake.peer_nss = sta->deflink.rx_nss;
	}
	if (old_state == IEEE80211_STA_AUTH && new_state == IEEE80211_STA_ASSOC) {
		fake.assoc_rates = sta->deflink.supp_rates[NL80211_BAND_5GHZ];
		fake.assoc_nss = sta->deflink.rx_nss;
		fake.assoc_ht = sta->deflink.ht_cap.ht_supported;
		fake.assoc_vht = sta->deflink.vht_cap.vht_supported;
		fake.assoc_bw = sta->deflink.bandwidth;
		fake.assoc_smps = sta->deflink.smps_mode;
		fake.assoc_mask0 = sta->deflink.ht_cap.mcs.rx_mask[0];
		fake.assoc_mask2 = sta->deflink.ht_cap.mcs.rx_mask[2];
	}
	record(MACPLAN_OP_STA_STATE, new_state);
	fake.sta_state = new_state;
	return op_fails(MACPLAN_OP_STA_STATE);
}

static void f_prepare(struct ieee80211_hw *hw, struct ieee80211_vif *vif, struct ieee80211_prep_tx_info *info)
{
	record(MACPLAN_OP_MGD_PREPARE_TX, 0);
}

static void f_complete(struct ieee80211_hw *hw, struct ieee80211_vif *vif, struct ieee80211_prep_tx_info *info)
{
	record(MACPLAN_OP_MGD_COMPLETE_TX, 0);
}

static void f_bss_info(struct ieee80211_hw *hw, struct ieee80211_vif *vif, struct ieee80211_bss_conf *info,
		       u64 changed)
{
	fake.legacy_bss_calls++;
	if (!(changed & BSS_CHANGED_ASSOC))
		return;
	if (vif->cfg.assoc)
		fake.legacy_joined++;
	else
		fake.legacy_left++;
}

static void f_link_info(struct ieee80211_hw *hw, struct ieee80211_vif *vif, struct ieee80211_bss_conf *info,
			u64 changed)
{
	u64 arg = changed == BSS_CHANGED_BSSID ? MACPLAN_BSS_BSSID : changed == BSS_CHANGED_QOS ? MACPLAN_BSS_QOS : 0xFFFF;

	record(MACPLAN_OP_BSS_INFO_CHANGED, arg);
}

static void f_vif_cfg(struct ieee80211_hw *hw, struct ieee80211_vif *vif, u64 changed)
{
	if (changed != BSS_CHANGED_ASSOC || vif->cfg.assoc != (fake.sta_state >= IEEE80211_STA_ASSOC))
		fake.vif_assoc_wrong++;
	if (!vif->cfg.assoc && fake.sta_state != IEEE80211_STA_NOTEXIST)
		fake.contract_errors++;
	record(MACPLAN_OP_VIF_CFG_CHANGED, 0);
}

static int f_conf_tx(struct ieee80211_hw *hw, struct ieee80211_vif *vif, unsigned int link_id, u16 ac,
		     const struct ieee80211_tx_queue_params *params)
{
	if (!params->aifs || !params->cw_min || params->cw_max < params->cw_min)
		fake.contract_errors++;
	fake.edca_acs |= 1u << ac;
	if (!fake.assigned)
		return 0;
	record(MACPLAN_OP_CONF_TX, ac);
	return 0;
}

static int f_set_key(struct ieee80211_hw *hw, enum set_key_cmd cmd, struct ieee80211_vif *vif,
		     struct ieee80211_sta *sta, struct ieee80211_key_conf *key)
{
	bool pairwise = key->flags & IEEE80211_KEY_FLAG_PAIRWISE;
	u32 *slot = pairwise ? &fake.keys_pairwise : &fake.keys_group;
	u64 arg;

	if (pairwise != (sta != NULL) || !key->keylen)
		fake.contract_errors++;
	if (cmd == SET_KEY) {
		u8 *dst = pairwise ? fake.last_ptk : fake.last_gtk;
		u32 i;

		(*slot)++;
		for (i = 0; i < 16 && i < key->keylen; i++)
			dst[i] = key->key[i];
		if (pairwise)
			fake.last_ptk_idx = key->keyidx;
		else
			fake.last_gtk_idx = key->keyidx;
		fake.last_key_link = key->link_id;
		fake.last_key_iv = key->iv_len;
		fake.last_key_icv = key->icv_len;
		arg = pairwise ? MACPLAN_KEY_SET_PAIRWISE : MACPLAN_KEY_SET_GROUP;
	} else {
		if (!*slot)
			fake.contract_errors++;
		(*slot)--;
		arg = pairwise ? MACPLAN_KEY_DEL_PAIRWISE : MACPLAN_KEY_DEL_GROUP;
	}
	record(MACPLAN_OP_SET_KEY, arg);
	return 0;
}

static void f_flush(struct ieee80211_hw *hw, struct ieee80211_vif *vif, u32 queues, bool drop)
{
	record(MACPLAN_OP_FLUSH, 0);
}

#define SEEN_MAX 8
static u16 seen_seq[SEEN_MAX];
static u8 seen_assign[SEEN_MAX];
static unsigned int seen_n;

static void f_tx(struct ieee80211_hw *hw, struct ieee80211_tx_control *control, struct sk_buff *skb)
{
	const struct ieee80211_hdr *hdr = (const struct ieee80211_hdr *)skb->data;

	fake.tx_calls++;
	if (seen_n < SEEN_MAX) {
		seen_seq[seen_n] = le16_to_cpu(hdr->seq_ctrl);
		seen_assign[seen_n] = (IEEE80211_SKB_CB(skb)->flags & IEEE80211_TX_CTL_ASSIGN_SEQ) != 0;
		seen_n++;
	}
	ieee80211_tx_status_skb(hw, skb);
}

static const struct ieee80211_ops fake_ops = {
	.tx = f_tx, .start = f_start, .stop = f_stop, .add_interface = f_add_interface,
	.remove_interface = f_remove_interface, .hw_scan = f_hw_scan, .cancel_hw_scan = f_cancel_hw_scan,
	.add_chanctx = f_add_chanctx, .remove_chanctx = f_remove_chanctx, .assign_vif_chanctx = f_assign,
	.unassign_vif_chanctx = f_unassign, .sta_state = f_sta_state, .mgd_prepare_tx = f_prepare,
	.mgd_complete_tx = f_complete, .bss_info_changed = f_bss_info,
	.link_info_changed = f_link_info, .vif_cfg_changed = f_vif_cfg,
	.conf_tx = f_conf_tx, .set_key = f_set_key, .flush = f_flush, .reconfig_complete = f_reconfig_complete,
	.prepare_multicast = f_prepare_multicast, .configure_filter = f_configure_filter,
};

static const struct ieee80211_ops bare_ops = { .tx = f_tx };

#define NO_TID 0xFF
#define FC_AUTH 0xB0
#define FC_QOS_DATA 0x88
#define FC_DATA 0x08
#define SEQ_STEP 0x10
static u32 woken_tid = NO_TID;

static void f_wake_tx_queue(struct ieee80211_hw *hw, struct ieee80211_txq *txq)
{
	struct sk_buff *skb;

	woken_tid = txq->tid;
	while ((skb = ieee80211_tx_dequeue(hw, txq)))
		ieee80211_tx_status_skb(hw, skb);
}

static struct ieee80211_rate g_rates[] = {
	{ .bitrate = 10 }, { .bitrate = 20 }, { .bitrate = 55 }, { .bitrate = 110 },
	{ .bitrate = 60 }, { .bitrate = 90 }, { .bitrate = 120 }, { .bitrate = 180 },
	{ .bitrate = 240 }, { .bitrate = 360 }, { .bitrate = 480 }, { .bitrate = 540 },
};

/* Scan bands: 2.4 GHz 1/6/13 and 5 GHz 36/52/149 with 52 disabled (as an NVM/regdomain would). */
static struct ieee80211_channel scan_ch_2ghz[] = {
	{ .band = NL80211_BAND_2GHZ, .hw_value = 1 }, { .band = NL80211_BAND_2GHZ, .hw_value = 6 },
	{ .band = NL80211_BAND_2GHZ, .hw_value = 13 },
};
static struct ieee80211_channel scan_ch_5ghz[] = {
	{ .band = NL80211_BAND_5GHZ, .hw_value = 36 },
	{ .band = NL80211_BAND_5GHZ, .hw_value = 52, .flags = IEEE80211_CHAN_DISABLED },
	{ .band = NL80211_BAND_5GHZ, .hw_value = 149 },
};
static struct ieee80211_supported_band scan_band_2ghz = {
	.band = NL80211_BAND_2GHZ, .channels = scan_ch_2ghz, .n_channels = ARRAY_SIZE(scan_ch_2ghz),
	.bitrates = g_rates, .n_bitrates = ARRAY_SIZE(g_rates),
};
static struct ieee80211_supported_band scan_band_5ghz = {
	.band = NL80211_BAND_5GHZ, .channels = scan_ch_5ghz, .n_channels = ARRAY_SIZE(scan_ch_5ghz),
	.bitrates = g_rates + 4, .n_bitrates = ARRAY_SIZE(g_rates) - 4,
};

/* 5 GHz band of a radio with HT (two streams) and VHT, for the AP capability checks. */
static struct ieee80211_supported_band ap_band_5ghz = {
	.band = NL80211_BAND_5GHZ, .channels = scan_ch_5ghz, .n_channels = ARRAY_SIZE(scan_ch_5ghz),
	.bitrates = g_rates + 4, .n_bitrates = ARRAY_SIZE(g_rates) - 4,
	.ht_cap = { .ht_supported = true, .mcs = { .rx_mask = { 0xff, 0xff } } },
	.vht_cap = { .vht_supported = true },
};

static void up_rx(void *ctx, struct sk_buff *skb)
{
	rx_seen++;
	rx_len_seen = skb->len;
	kfree_skb(skb);
}

static void up_tx_status(void *ctx, struct sk_buff *skb, bool acked)
{
	if (acked)
		tx_acked++;
	else
		tx_dropped++;
	kfree_skb(skb);
}

static void up_scan_done(void *ctx, bool aborted) { scan_done_seen++; }
static void up_beacon_loss(void *ctx) { beacon_loss_seen++; }
static void up_conn_loss(void *ctx) { conn_loss_seen++; }
static void up_restart(void *ctx) { restart_seen++; }

static const struct lkpi80211_upcalls upcalls = {
	up_rx, up_tx_status, up_scan_done, up_beacon_loss, up_conn_loss, up_restart,
};

static u32 checks, failures;

static void zero(void *ptr, u32 size)
{
	u8 *p = ptr;

	while (size--)
		*p++ = 0;
}

static void check(int ok, const char *what)
{
	checks++;
	if (ok)
		return;
	failures++;
	out("FAIL ");
	out(what);
	out("\n");
}

static int read_line(char *buf)
{
	u32 n = 0;
	char c;

	while (n < LINE_MAX_BYTES - 1 && sys3(SYS_READ, 0, (long)&c, 1) == 1) {
		if (c == '\n')
			break;
		buf[n++] = c;
	}
	buf[n] = 0;
	return n;
}

static int tokenize(char *line, long *tok)
{
	int n = 0;
	char *p = line;

	while (*p && n < MAX_TOKENS) {
		long v = 0;
		int neg = 0;

		while (*p == ' ')
			p++;
		if (*p == '-') {
			neg = 1;
			p++;
		}
		if (*p < '0' || *p > '9')
			break;
		while (*p >= '0' && *p <= '9')
			v = v * 10 + (*p++ - '0');
		tok[n++] = neg ? -v : v;
	}
	return n;
}

static u64 norm(u32 op, u64 arg)
{
	return op == MACPLAN_OP_VIF_CFG_CHANGED ? 0 : arg;
}

static int log_matches(const long *want, int n)
{
	int i;

	if (fake.count != (u32)n)
		return 0;
	for (i = 0; i < n; i++) {
		u32 op = want[i] & MACPLAN_OP_MASK;
		u64 arg = (u64)want[i] >> MACPLAN_ARG_SHIFT;

		if (fake.log[i].op != op || fake.log[i].arg != norm(op, arg))
			return 0;
	}
	return 1;
}

static u32 expected_sta;

static void track_expected(const long *want, int n)
{
	int i;

	for (i = 0; i < n; i++)
		if ((want[i] & MACPLAN_OP_MASK) == MACPLAN_OP_STA_STATE)
			expected_sta = (u64)want[i] >> MACPLAN_ARG_SHIFT;
}

static void traffic(struct ieee80211_hw *hw)
{
	struct sk_buff *skb = alloc_skb(FRAME_BYTES + HEADROOM, 0);
	struct lkpi80211_state st;

	lkpi80211_state_get(hw, &st);
	if (!skb)
		return;
	skb_reserve(skb, HEADROOM);
	skb_put(skb, FRAME_BYTES);
	if (st.started) {
		lkpi80211_tx(hw, skb);
		skb = alloc_skb(FRAME_BYTES, 0);
		if (skb)
			ieee80211_rx_napi(hw, NULL, skb, NULL);
	} else
		kfree_skb(skb);
}

static void replay(struct ieee80211_hw *hw)
{
	char line[LINE_MAX_BYTES];
	long tok[MAX_TOKENS];
	u32 events = 0, applied = 0, refused = 0, last_phase_ok = 1;

	while (read_line(line)) {
		int n = tokenize(line + 3, tok);
		struct lkpi80211_state st;
		int rc;
		u64 ops[MAX_TOKENS];
		int i;

		if (n < 2)
			continue;
		events++;
		if (tok[1] < 0) {
			refused++;
			continue;
		}
		fake.count = 0;
		for (i = 0; i < tok[1]; i++)
			ops[i] = tok[2 + i];
		rc = lkpi80211_apply(hw, ops, tok[1]);
		applied++;
		if (tok[0] == EV_SCAN_DONE) {
			struct cfg80211_scan_info info = { false };

			ieee80211_scan_completed(hw, &info);
		}
		if ((rc || !log_matches(tok + 2, tok[1])) && last_phase_ok) {
			out_num("mismatch at event ", events);
			out_num("rc=", (u64)(long)rc);
			out_num("logged=", fake.count);
			out_num("expected=", tok[1]);
			last_phase_ok = 0;
		}
		track_expected(tok + 2, tok[1]);
		lkpi80211_state_get(hw, &st);
		if (st.sta_state != expected_sta || fake.sta_state != expected_sta)
			last_phase_ok = 0;
		if (st.started && st.iface && (events % 7) == 0)
			traffic(hw);
	}
	check(last_phase_ok, "fuzz replay: driver op log equals planner ops, sta state tracked");
	check(applied > 3000, "fuzz replay: enough accepted events");
	check(fake.contract_errors == 0, "fuzz replay: fake driver saw no contract violation");
	check(fake.vif_assoc_wrong == 0, "fuzz replay: vif assoc flag consistent");
	out_num("events=", events);
	out_num("applied=", applied);
	out_num("refused=", refused);
	out_num("tx_calls=", fake.tx_calls);
	out_num("rx_seen=", rx_seen);
}

static void refusals(struct ieee80211_hw *hw)
{
	struct lkpi80211_state st;
	u64 sta_auth[1] = { MACPLAN_OP_STA_STATE | (IEEE80211_STA_AUTH << MACPLAN_ARG_SHIFT) };
	u64 add_ctx[1] = { MACPLAN_OP_ADD_CHANCTX };
	u64 start[1] = { MACPLAN_OP_START };
	u64 up[2] = { MACPLAN_OP_START, MACPLAN_OP_ADD_INTERFACE };
	u64 bad[1] = { 99 };
	u64 chain[3] = { MACPLAN_OP_ADD_CHANCTX, MACPLAN_OP_ASSIGN_VIF_CHANCTX,
			 MACPLAN_OP_STA_STATE | (IEEE80211_STA_AUTH << MACPLAN_ARG_SHIFT) };
	u64 key[1] = { MACPLAN_OP_SET_KEY | (MACPLAN_KEY_SET_PAIRWISE << MACPLAN_ARG_SHIFT) };
	u64 down[5] = { MACPLAN_OP_UNASSIGN_VIF_CHANCTX, MACPLAN_OP_REMOVE_CHANCTX,
			MACPLAN_OP_REMOVE_INTERFACE, MACPLAN_OP_STOP, MACPLAN_OP_STOP };

	check(lkpi80211_apply(hw, sta_auth, 1) == LKPI80211_EPROTO, "refusal: sta_state before start/chanctx");
	check(lkpi80211_apply(hw, add_ctx, 1) == LKPI80211_EPROTO, "refusal: chanctx without interface");
	check(lkpi80211_apply(hw, up, 2) == 0, "start + add_interface accepted");
	check(fake.edca_acs == EDCA_ALL_ACS, "add_interface sets default EDCA on every AC");
	check(fake.mc_prepared == 1 && fake.mc_configured == 1, "add_interface prepares the multicast list and configures the filter once");
	check(fake.contract_errors == 0, "receive filter contract: cookie handed over and unhandled flag cleared");
	check(lkpi80211_apply(hw, start, 1) == LKPI80211_EPROTO, "refusal: double start");
	check(lkpi80211_apply(hw, bad, 1) == LKPI80211_EINVAL, "refusal: unknown op");
	check(lkpi80211_apply(hw, chain, 3) == LKPI80211_EPROTO, "refusal: sta_state skipping NONE stops the chain");
	lkpi80211_state_get(hw, &st);
	check(st.chanctx && st.assigned && st.sta_state == 0, "chain applied up to the refused step");
	check(lkpi80211_apply(hw, key, 1) == LKPI80211_EPROTO, "refusal: key before association");
	fake.count = 0;
	fake.fail_op = MACPLAN_OP_STA_STATE;
	fake.fail_rc = -5;
	chain[2] = MACPLAN_OP_STA_STATE | (IEEE80211_STA_NONE << MACPLAN_ARG_SHIFT);
	check(lkpi80211_apply(hw, chain + 2, 1) == -5, "driver error is returned");
	lkpi80211_state_get(hw, &st);
	check(st.sta_state == 0, "failed sta_state does not advance the shim state");
	fake.fail_op = 0;
	check(lkpi80211_apply(hw, down, 5) == LKPI80211_EPROTO, "refusal: second stop after ordered teardown");
}

static void bare_driver(void)
{
	struct ieee80211_hw *hw = ieee80211_alloc_hw(16, &bare_ops);

	check(hw != NULL, "bare driver allocates");
	check(ieee80211_register_hw(hw) == LKPI80211_EINVAL, "register refuses driver without mandatory ops");
	ieee80211_free_hw(hw);
	check(ieee80211_alloc_hw(PRIV_OVERSIZE_BYTES, &fake_ops) == NULL, "oversized priv refused");
}

/* Length of a `bytes`-long frame with `rx_flags` as delivered by ieee80211_rx_napi; 0 when the shim dropped it. */
static u32 rx_through_shim(struct ieee80211_hw *hw, u32 bytes, u32 rx_flags)
{
	struct sk_buff *skb = alloc_skb(FRAME_BYTES, 0);
	u32 before = rx_seen;

	if (!skb)
		return 0;
	skb_put(skb, bytes);
	IEEE80211_SKB_RXCB(skb)->flag = rx_flags;
	ieee80211_rx_napi(hw, NULL, skb, NULL);
	return rx_seen == before ? 0 : rx_len_seen;
}

static void rx_fcs_checks(struct ieee80211_hw *hw)
{
	check(rx_through_shim(hw, FRAME_BYTES, 0) == FRAME_BYTES, "rx: frame passes unchanged without RX_INCLUDES_FCS");
	ieee80211_hw_set(hw, RX_INCLUDES_FCS);
	check(rx_through_shim(hw, FRAME_BYTES, 0) == FRAME_BYTES - FCS_BYTES, "rx: trailing FCS stripped like mac80211");
	check(rx_through_shim(hw, FCS_BYTES - 1, 0) == 0, "rx: frame shorter than the FCS dropped");
	__clear_bit(IEEE80211_HW_RX_INCLUDES_FCS, hw->flags);
	check(rx_through_shim(hw, FRAME_BYTES, RX_FLAG_FAILED_FCS_CRC) == 0, "rx: frame with failed FCS dropped");
	check(rx_through_shim(hw, FRAME_BYTES, RX_FLAG_FAILED_PLCP_CRC) == 0, "rx: frame with failed PLCP dropped");
}

/* True when a status report carrying `info_flags` reaches the stack as acked. */
static bool tx_status_acked(struct ieee80211_hw *hw, u32 info_flags)
{
	struct sk_buff *skb = alloc_skb(FRAME_BYTES, 0);
	u32 before = tx_acked;

	if (!skb)
		return false;
	skb_put(skb, FRAME_BYTES);
	IEEE80211_SKB_CB(skb)->flags = info_flags;
	ieee80211_tx_status_skb(hw, skb);
	return tx_acked != before;
}

static void tx_status_checks(struct ieee80211_hw *hw)
{
	check(tx_status_acked(hw, IEEE80211_TX_STAT_ACK), "tx status: the driver's ACK flag is reported as acked");
	check(!tx_status_acked(hw, 0), "tx status: a frame without the ACK flag is reported as not acked");
}

/* How many sample lines the diagnostics printed for one authentication frame sent by `ta`. */
static u32 sampled_mgmt_from(const u8 *ta)
{
	struct ieee80211_rx_status status = { 0 };
	u8 frame[24] = { 0xb0, 0x00 };
	u32 before = rxf_lines;

	memcpy(frame + 10, ta, ETH_ALEN);
	lkpi_diag_note_rx_frame(frame, sizeof(frame), &status);
	return rxf_lines - before;
}

static void diag_sample_checks(void)
{
	static const u8 ap[ETH_ALEN] = { 0x02, 0x11, 0x22, 0x33, 0x44, 0x55 };
	static const u8 stranger[ETH_ALEN] = { 0x02, 0x66, 0x77, 0x88, 0x99, 0xaa };
	static const u8 other_ap[ETH_ALEN] = { 0x02, 0xbb, 0xcc, 0xdd, 0xee, 0xff };
	int i;

	check(sampled_mgmt_from(ap) == 0, "diag: no management sample before a join target is set");
	lkpi_diag_set_target(ap);
	check(sampled_mgmt_from(stranger) == 0, "diag: a stranger's management frame is not sampled");
	check(sampled_mgmt_from(ap) == 1, "diag: a management frame of the join target is sampled");
	for (i = 0; i < 20; i++)
		sampled_mgmt_from(ap);
	check(sampled_mgmt_from(ap) == 0, "diag: management samples stop once the budget is spent");
	lkpi_diag_set_target(ap);
	check(sampled_mgmt_from(ap) == 0, "diag: a retry against the same AP keeps the spent budget");
	lkpi_diag_set_target(other_ap);
	check(sampled_mgmt_from(other_ap) == 1, "diag: a new join target gets a fresh budget");
}

static void upcall_paths(struct ieee80211_hw *hw)
{
	struct cfg80211_scan_info info = { false };
	struct sk_buff *skb;
	struct lkpi80211_state st;
	u64 up[3] = { MACPLAN_OP_START, MACPLAN_OP_ADD_INTERFACE, MACPLAN_OP_HW_SCAN };
	u64 stop_scan[1] = { MACPLAN_OP_CANCEL_HW_SCAN };
	u64 joined_scan[2] = { MACPLAN_OP_ADD_CHANCTX, MACPLAN_OP_HW_SCAN };
	u64 drop_ctx[1] = { MACPLAN_OP_REMOVE_CHANCTX };

	lkpi_wifi_set_scan_prepare_hook(f_scan_prepare);
	check(lkpi80211_apply(hw, up, 3) == 0, "upcalls: start, interface, scan");
	check(prepare_calls == 1 && prepare_at_scan == 1, "scan prepare hook runs once, before the driver's hw_scan");
	check(fake.scan_duration == PREPARE_DURATION_MS, "the driver's hw_scan sees the request as the prepare hook left it");
	check(fake.scan_channels == 5, "scan request carries every enabled channel of both bands");
	check(fake.scan_5ghz == 2, "scan request covers 5 GHz (phone hotspots live there)");
	check(fake.scan_disabled == 0, "scan request skips disabled channels");
	ieee80211_scan_completed(hw, &info);
	check(scan_done_seen == 1, "upcall scan_done delivered once");
	ieee80211_scan_completed(hw, &info);
	check(scan_done_seen == 1, "spurious scan_completed ignored");
	lkpi80211_state_get(hw, &st);
	check(!st.scanning, "scan flag cleared by completion");
	check(lkpi80211_apply(hw, stop_scan, 1) == LKPI80211_EPROTO, "cancel_hw_scan without scan refused");
	check(lkpi80211_apply(hw, joined_scan, 2) == 0 && prepare_calls == 1, "no prepare hook while a channel context is assigned");
	ieee80211_scan_completed(hw, &info);
	check(lkpi80211_apply(hw, drop_ctx, 1) == 0, "upcalls: channel context removed again");
	lkpi_wifi_set_scan_prepare_hook(NULL);
	skb = alloc_skb(FRAME_BYTES, 0);
	ieee80211_free_txskb(hw, skb);
	check(tx_dropped == 1, "free_txskb reports an unacked frame");
	skb = alloc_skb(FRAME_BYTES, 0);
	ieee80211_rx_napi(hw, NULL, skb, NULL);
	check(rx_seen > 0, "rx upcall delivered");
	rx_fcs_checks(hw);
	tx_status_checks(hw);
	diag_sample_checks();
}

static void skb_pool(void)
{
	struct sk_buff *held[SKB_HELD_MAX];
	u32 got = 0, i, pool = lkpi_skb_pool_size(), errors = lkpi_skb_error_count();
	struct sk_buff *skb;
	struct sk_buff_head q;

	check(pool + SKB_EXTRA_TRIES <= SKB_HELD_MAX, "test array is larger than the pool");
	for (i = 0; i < pool + SKB_EXTRA_TRIES; i++) {
		held[i] = alloc_skb(128, 0);
		if (held[i])
			got++;
	}
	check(got == lkpi_skb_pool_size() - (pool - got) && got <= pool, "pool hands out at most its size");
	check(lkpi_skb_free_count() == pool - got, "free counter follows allocations");
	check(lkpi_skb_error_count() > errors, "exhaustion is counted");
	for (i = 0; i < pool + SKB_EXTRA_TRIES; i++)
		if (held[i])
			kfree_skb(held[i]);
	check(lkpi_skb_free_count() == pool, "every skb returned");
	errors = lkpi_skb_error_count();
	skb = alloc_skb(100, 0);
	kfree_skb(skb);
	kfree_skb(skb);
	check(lkpi_skb_error_count() == errors + 1 && lkpi_skb_free_count() == pool, "double free detected, no counter inflation");
	skb = alloc_skb(100, 0);
	skb_reserve(skb, 20);
	check(skb_headroom(skb) == 20 && skb_tailroom(skb) == 80, "reserve moves headroom");
	check(skb_put(skb, 60) != NULL && skb->len == 60 && skb_tailroom(skb) == 20, "put grows len");
	check(skb_put(skb, 21) == NULL, "put beyond end refused");
	check(skb_push(skb, 20) != NULL && skb->len == 80 && skb_headroom(skb) == 0, "push uses headroom");
	check(skb_push(skb, 1) == NULL, "push beyond head refused");
	check(skb_pull(skb, 80) != NULL && skb->len == 0, "pull shrinks len");
	check(skb_pull(skb, 1) == NULL, "pull beyond len refused");
	skb_queue_head_init(&q);
	__skb_queue_tail(&q, skb);
	check(skb_queue_len(&q) == 1 && __skb_dequeue(&q) == skb && __skb_dequeue(&q) == NULL, "queue order and empty dequeue");
	kfree_skb(skb);
	check(alloc_skb(SKB_OVERSIZE_BYTES, 0) == NULL, "oversized skb refused");
	check(lkpi_skb_free_count() == pool, "pool whole after the tests");
}

static u32 count_logged(u32 op)
{
	u32 i, n = 0;

	for (i = 0; i < fake.count && i < LOG_MAX; i++)
		n += fake.log[i].op == op;
	return n;
}

/* The driver marks its own restart state first (iwlmvm: IWL_MVM_STATUS_HW_RESTART_REQUESTED), then asks for the restart. */
static void driver_requests_restart(struct ieee80211_hw *hw)
{
	fake.restart_requested = true;
	ieee80211_restart_hw(hw);
}

static void restart_paths(struct ieee80211_hw *hw)
{
	struct lkpi80211_state st;
	struct sk_buff *skb = alloc_skb(FRAME_BYTES, 0);
	u64 leave[3] = { MACPLAN_OP_STA_STATE | (IEEE80211_STA_NONE << MACPLAN_ARG_SHIFT),
			 MACPLAN_OP_UNASSIGN_VIF_CHANCTX, MACPLAN_OP_REMOVE_CHANCTX };
	u64 rejoin[3] = { MACPLAN_OP_ADD_CHANCTX, MACPLAN_OP_ASSIGN_VIF_CHANCTX,
			  MACPLAN_OP_STA_STATE | (IEEE80211_STA_NONE << MACPLAN_ARG_SHIFT) };
	u32 logged;
	u32 contract_before = fake.contract_errors;

	check(lkpi80211_tx(hw, skb) == LKPI80211_EPROTO, "restart: frames are refused while the restart is pending");
	kfree_skb(skb);
	fake.count = 0;
	check(lkpi80211_restart_service(hw) == 1, "restart: pending restart runs once");
	check(lkpi80211_restart_service(hw) == 0, "restart: nothing runs when no restart is pending");
	check(count_logged(MACPLAN_OP_STA_STATE) + count_logged(MACPLAN_OP_STOP) + count_logged(MACPLAN_OP_REMOVE_INTERFACE) +
	      count_logged(MACPLAN_OP_UNASSIGN_VIF_CHANCTX) + count_logged(MACPLAN_OP_REMOVE_CHANCTX) +
	      count_logged(MACPLAN_OP_SET_KEY) == 0, "restart: nothing is removed from the dead firmware");
	check(count_logged(MACPLAN_OP_START) == 1, "restart: the driver is started again without a stop");
	check(fake.cleanup_ifaces == 1 && fake.cleanup_stas == 1,
	      "restart: start still sees the interface and the station through the iterators");
	check(fake.log[fake.count - 1].op == MACPLAN_OP_ADD_INTERFACE, "restart: interface added last");
	check(fake.reconfig_done == 1 && !fake.in_restart, "restart: the driver is told that the reconfiguration is complete");
	check(fake.ticks_at_start > 0, "restart: work items that are due run before the driver restarts");
	lkpi80211_state_get(hw, &st);
	check(st.started && st.iface && !st.chanctx && !st.assigned && st.sta_state == IEEE80211_STA_NOTEXIST,
	      "restart: state is idle with the interface up");
	check(fake.contract_errors == contract_before, "restart: the driver contract held");
	logged = fake.count;
	skb = alloc_skb(FRAME_BYTES, 0);
	check(lkpi80211_tx(hw, skb) == LKPI80211_EPROTO, "restart: frames of the lost session are refused");
	kfree_skb(skb);
	check(lkpi80211_apply(hw, leave, 3) == 0 && fake.count == logged,
	      "restart: leave steps of the lost session are accepted without touching the driver");
	check(lkpi80211_apply(hw, rejoin, 3) == 0, "restart: a new join works after the restart");
	lkpi80211_state_get(hw, &st);
	check(st.sta_state == IEEE80211_STA_NONE && st.assigned, "restart: joined again");
	fake.count = 0;
	fake.fail_op = MACPLAN_OP_START;
	fake.fail_rc = -5;
	driver_requests_restart(hw);
	while (lkpi80211_restart_service(hw))
		;
	check(count_logged(MACPLAN_OP_START) == 3, "restart: failed start retried three times then given up");
	fake.fail_op = 0;
	/* After a firmware error the OS wlan stack stops polling rx_take; one op must still start the restart. */
	fake.count = 0;
	driver_requests_restart(hw);
	check(lkpi80211_op(hw, MACPLAN_OP_FLUSH, 0) == 0, "restart: an op after the error is accepted");
	check(count_logged(MACPLAN_OP_START) == 1, "restart: a single op starts the pending restart");
	check(lkpi80211_restart_service(hw) == 0, "restart: the op consumed the pending restart");
}

static void upcall_guards(struct ieee80211_hw *hw)
{
	struct lkpi80211_state st;
	u64 join[5] = { MACPLAN_OP_ADD_CHANCTX, MACPLAN_OP_ASSIGN_VIF_CHANCTX,
			MACPLAN_OP_BSS_INFO_CHANGED | (MACPLAN_BSS_BSSID << MACPLAN_ARG_SHIFT),
			MACPLAN_OP_STA_STATE | (IEEE80211_STA_NONE << MACPLAN_ARG_SHIFT),
			MACPLAN_OP_STA_STATE | (IEEE80211_STA_AUTH << MACPLAN_ARG_SHIFT) };
	u64 unassign[1] = { MACPLAN_OP_UNASSIGN_VIF_CHANCTX };
	u64 assoc[1] = { MACPLAN_OP_STA_STATE | (IEEE80211_STA_ASSOC << MACPLAN_ARG_SHIFT) };

	check(lkpi80211_apply(hw, join, 5) == 0, "join to AUTH accepted");
	lkpi80211_state_get(hw, &st);
	check(st.sta_state == IEEE80211_STA_AUTH, "shim sta state AUTH");
	check(fake.peer_rates == CCK_MANDATORY_RATES, "AP station starts with the mandatory 2.4 GHz rates");
	check(fake.peer_nss == 1, "AP station starts with one spatial stream");
	check(fake.legacy_bss_calls == 0, "BSS changes go to link_info_changed, not bss_info_changed");
	ieee80211_beacon_loss(seen_vif);
	check(beacon_loss_seen == 0, "beacon loss before association ignored");
	ieee80211_connection_loss(seen_vif);
	check(conn_loss_seen == 1, "connection loss at AUTH delivered");
	check(lkpi80211_apply(hw, unassign, 1) == LKPI80211_EPROTO, "refusal: unassign while the station exists");
	check(lkpi80211_apply(hw, assoc, 1) == 0, "assoc step accepted");
	ieee80211_beacon_loss(seen_vif);
	check(beacon_loss_seen == 1, "beacon loss when associated delivered");
	{
		u8 ptk[16], gtk2[16], gtk1[16];
		u64 set_keys[2] = {
			MACPLAN_OP_SET_KEY | (MACPLAN_KEY_SET_PAIRWISE << MACPLAN_ARG_SHIFT),
			MACPLAN_OP_SET_KEY | (MACPLAN_KEY_SET_GROUP << MACPLAN_ARG_SHIFT),
		};
		u64 rekey_gtk[2] = {
			MACPLAN_OP_SET_KEY | (MACPLAN_KEY_DEL_GROUP << MACPLAN_ARG_SHIFT),
			MACPLAN_OP_SET_KEY | (MACPLAN_KEY_SET_GROUP << MACPLAN_ARG_SHIFT),
		};
		u64 teardown_rejoin[10] = {
			MACPLAN_OP_SET_KEY | (MACPLAN_KEY_DEL_GROUP << MACPLAN_ARG_SHIFT),
			MACPLAN_OP_SET_KEY | (MACPLAN_KEY_DEL_PAIRWISE << MACPLAN_ARG_SHIFT),
			MACPLAN_OP_STA_STATE | (IEEE80211_STA_AUTH << MACPLAN_ARG_SHIFT),
			MACPLAN_OP_STA_STATE | (IEEE80211_STA_NONE << MACPLAN_ARG_SHIFT),
			MACPLAN_OP_STA_STATE | (IEEE80211_STA_NOTEXIST << MACPLAN_ARG_SHIFT),
			MACPLAN_OP_VIF_CFG_CHANGED,
			MACPLAN_OP_UNASSIGN_VIF_CHANCTX,
			MACPLAN_OP_REMOVE_CHANCTX,
			MACPLAN_OP_ADD_CHANCTX,
			MACPLAN_OP_ASSIGN_VIF_CHANCTX,
		};
		u64 rejoin_sta[3] = {
			MACPLAN_OP_STA_STATE | (IEEE80211_STA_NONE << MACPLAN_ARG_SHIFT),
			MACPLAN_OP_STA_STATE | (IEEE80211_STA_AUTH << MACPLAN_ARG_SHIFT),
			MACPLAN_OP_STA_STATE | (IEEE80211_STA_ASSOC << MACPLAN_ARG_SHIFT),
		};
		u32 i;
		bool ptk_match = true, gtk2_match = true, gtk1_match = true;
		struct sk_buff *rx;
		u8 out[64];
		bool dec = false;
		long long rlen;

		for (i = 0; i < 16; i++) {
			ptk[i] = (u8)(0x10 + i);
			gtk2[i] = (u8)(0xA0 + i);
			gtk1[i] = (u8)(0xB0 + i);
		}
		check(lkpi80211_stage_key(hw, true, 0, ptk, 16) == 0, "stage pairwise key");
		check(lkpi80211_stage_key(hw, false, 2, gtk2, 16) == 0, "stage group key idx 2");
		check(lkpi80211_apply(hw, set_keys, 2) == 0, "apply staged keys");
		for (i = 0; i < 16; i++) {
			if (fake.last_ptk[i] != ptk[i]) ptk_match = false;
			if (fake.last_gtk[i] != gtk2[i]) gtk2_match = false;
		}
		check(ptk_match && fake.last_ptk_idx == 0, "driver received real PTK bytes");
		check(gtk2_match && fake.last_gtk_idx == 2, "driver received real GTK bytes and keyidx 2");
		check(fake.last_key_link == -1 && fake.last_key_iv == 8 && fake.last_key_icv == 8, "key metadata matches non-MLO CCMP");
		check(lkpi80211_stage_key(hw, false, 1, gtk1, 16) == 0, "stage rekey GTK idx 1");
		check(lkpi80211_apply(hw, rekey_gtk, 2) == 0, "GTK rekey del+set preserves staged key");
		for (i = 0; i < 16; i++) {
			if (fake.last_gtk[i] != gtk1[i]) gtk1_match = false;
		}
		check(gtk1_match && fake.last_gtk_idx == 1, "driver received rekeyed GTK bytes and keyidx 1");

		rx = alloc_skb(64, 0);
		if (rx) {
			u8 *p = skb_put(rx, 26 + 8 + 12);
			zero(p, 26 + 8 + 12);
			p[0] = 0x88;
			p[1] = 0x42;
			for (i = 0; i < 8; i++) p[26 + i] = (u8)(0xE0 + i);
			for (i = 0; i < 12; i++) p[34 + i] = (u8)(0x30 + i);
			IEEE80211_SKB_RXCB(rx)->flag = RX_FLAG_DECRYPTED | RX_FLAG_MIC_STRIPPED;
			rlen = lkpi80211_rx_copy(rx, out, sizeof(out), &dec);
			check(rlen == 38 && dec && (out[1] & 0x40) == 0 && out[26] == 0x30 && out[37] == 0x3B,
			      "rx_copy strips CCMP IV and Protected bit on HW-decrypted frame");
			IEEE80211_SKB_RXCB(rx)->flag = 0;
			rlen = lkpi80211_rx_copy(rx, out, sizeof(out), &dec);
			check(rlen == 46 && !dec && (out[1] & 0x40) == 0x40 && out[26] == 0xE0,
			      "rx_copy preserves SW-encrypted frame untouched");
			kfree_skb(rx);
		}

		check(lkpi80211_apply(hw, teardown_rejoin, 10) == 0, "teardown and re-add chanctx");
		check(lkpi80211_apply(hw, rejoin_sta, 3) == 0, "rejoin station to ASSOC");
		check(fake.sta_dirty == 0 && fake.txq_dirty == 0 && fake.chanctx_dirty == 0,
		      "reconnect resets sta.priv, txq drv_priv and chanctx.priv");
	}
	driver_requests_restart(hw);
	check(restart_seen == 1, "restart upcall delivered");
	restart_paths(hw);
}

static bool starts_with(const char *s, const char *prefix)
{
	while (*prefix)
		if (*s++ != *prefix++)
			return false;
	return true;
}

int _printk(const char *fmt, ...)
{
	if (starts_with(fmt, "lkpi: rxf "))
		rxf_lines++;
	return 0;
}

static void send_frame(struct ieee80211_hw *hw, u8 frame_control)
{
	struct sk_buff *skb = alloc_skb(FRAME_BYTES, 0);
	u8 *p;

	if (!skb)
		return;
	p = skb_put(skb, FRAME_BYTES);
	zero(p, FRAME_BYTES);
	p[0] = frame_control;
	woken_tid = NO_TID;
	check(lkpi80211_tx(hw, skb) == 0, "txq: frame accepted");
}

/* Management frames take the driver path mac80211 would: ops->tx unless the driver set STA_MMPDU_TXQ. */
static void mgmt_txq_routing(void)
{
	static struct ieee80211_ops txq_ops;
	struct ieee80211_hw *hw;
	u64 join[5] = { MACPLAN_OP_START, MACPLAN_OP_ADD_INTERFACE, MACPLAN_OP_ADD_CHANCTX,
			MACPLAN_OP_ASSIGN_VIF_CHANCTX, MACPLAN_OP_STA_STATE | (IEEE80211_STA_NONE << MACPLAN_ARG_SHIFT) };
	u32 tx_before;

	zero(&fake, sizeof(fake));
	txq_ops = fake_ops;
	txq_ops.wake_tx_queue = f_wake_tx_queue;
	hw = ieee80211_alloc_hw(64, &txq_ops);
	hw->sta_data_size = 32;
	hw->txq_data_size = 32;
	hw->chanctx_data_size = 32;
	check(ieee80211_register_hw(hw) == 0, "txq: hw registered");
	lkpi80211_set_upcalls(hw, &upcalls, NULL);
	check(lkpi80211_apply(hw, join, 5) == 0, "txq: joined to NONE");
	tx_before = fake.tx_calls;
	send_frame(hw, FC_AUTH);
	check(fake.tx_calls == tx_before + 1 && woken_tid == NO_TID,
	      "txq: auth goes through ops->tx without STA_MMPDU_TXQ (rtw89)");
	send_frame(hw, FC_QOS_DATA);
	check(woken_tid == 0, "txq: QoS data goes through the TID 0 queue");
	ieee80211_hw_set(hw, STA_MMPDU_TXQ);
	send_frame(hw, FC_AUTH);
	check(woken_tid == IEEE80211_NUM_TIDS, "txq: auth goes through the management TXQ with STA_MMPDU_TXQ (iwlmvm)");
	ieee80211_unregister_hw(hw);
	ieee80211_free_hw(hw);
}

/* iwlmvm for the 8265 has the interface from before multi-link: bss_info_changed is all it hears. Without the association
 * it never asks for air time, and the handshake waits in its queue. */
static void legacy_driver(void)
{
	static struct ieee80211_ops legacy_ops;
	struct ieee80211_hw *hw;
	u64 join[8] = { MACPLAN_OP_START, MACPLAN_OP_ADD_INTERFACE, MACPLAN_OP_ADD_CHANCTX, MACPLAN_OP_ASSIGN_VIF_CHANCTX,
			MACPLAN_OP_STA_STATE | (IEEE80211_STA_NONE << MACPLAN_ARG_SHIFT),
			MACPLAN_OP_STA_STATE | (IEEE80211_STA_AUTH << MACPLAN_ARG_SHIFT),
			MACPLAN_OP_STA_STATE | (IEEE80211_STA_ASSOC << MACPLAN_ARG_SHIFT), MACPLAN_OP_VIF_CFG_CHANGED };
	u64 leave[4] = { MACPLAN_OP_STA_STATE | (IEEE80211_STA_AUTH << MACPLAN_ARG_SHIFT),
			 MACPLAN_OP_STA_STATE | (IEEE80211_STA_NONE << MACPLAN_ARG_SHIFT),
			 MACPLAN_OP_STA_STATE | (IEEE80211_STA_NOTEXIST << MACPLAN_ARG_SHIFT), MACPLAN_OP_VIF_CFG_CHANGED };

	zero(&fake, sizeof(fake));
	legacy_ops = fake_ops;
	legacy_ops.link_info_changed = NULL;
	legacy_ops.vif_cfg_changed = NULL;
	hw = ieee80211_alloc_hw(64, &legacy_ops);
	hw->sta_data_size = 32;
	hw->chanctx_data_size = 32;
	check(ieee80211_register_hw(hw) == 0, "legacy: hw registered");
	lkpi80211_set_upcalls(hw, &upcalls, NULL);
	check(lkpi80211_apply(hw, join, 8) == 0, "legacy: joined");
	check(fake.legacy_joined == 1 && fake.legacy_left == 0, "legacy: the driver hears that it is associated");
	check(lkpi80211_apply(hw, leave, 4) == 0, "legacy: left");
	check(fake.legacy_joined == 1 && fake.legacy_left == 1, "legacy: the driver hears that it is no longer associated");
	ieee80211_unregister_hw(hw);
	ieee80211_free_hw(hw);
}

/* mac80211 numbers frames that are not QoS data from one counter per interface and flags them ASSIGN_SEQ. The OS stack
 * builds every frame with sequence 0; an AP then drops every retransmission as a duplicate. */
static void tx_sequence(void)
{
	u64 join[5] = { MACPLAN_OP_START, MACPLAN_OP_ADD_INTERFACE, MACPLAN_OP_ADD_CHANCTX,
			MACPLAN_OP_ASSIGN_VIF_CHANCTX, MACPLAN_OP_STA_STATE | (IEEE80211_STA_NONE << MACPLAN_ARG_SHIFT) };
	struct ieee80211_hw *hw;

	zero(&fake, sizeof(fake));
	hw = ieee80211_alloc_hw(64, &fake_ops);
	hw->sta_data_size = 32;
	hw->txq_data_size = 32;
	hw->chanctx_data_size = 32;
	check(ieee80211_register_hw(hw) == 0, "seq: hw registered");
	lkpi80211_set_upcalls(hw, &upcalls, NULL);
	check(lkpi80211_apply(hw, join, 5) == 0, "seq: joined to NONE");
	seen_n = 0;
	send_frame(hw, FC_DATA);
	send_frame(hw, FC_DATA);
	send_frame(hw, FC_AUTH);
	send_frame(hw, FC_QOS_DATA);
	check(seen_n == 4, "seq: four frames reached ops->tx");
	check(seen_assign[0] && seen_assign[1] && seen_assign[2], "seq: data and management frames are flagged ASSIGN_SEQ");
	check(seen_seq[1] == (u16)(seen_seq[0] + SEQ_STEP) && seen_seq[2] == (u16)(seen_seq[1] + SEQ_STEP),
	      "seq: one counter numbers them, one sequence number apart");
	check(!seen_assign[3] && seen_seq[3] == 0, "seq: QoS data is left to the driver, mac80211 numbers it per TID");
	ieee80211_unregister_hw(hw);
	ieee80211_free_hw(hw);
}

#define AP_FC_BEACON 0x80
#define AP_FC_ASSOC_RESP 0x10
#define AP_HEADER_BYTES 24
#define AP_BSSID_OFFSET 16
#define AP_BEACON_FIXED_BYTES 12
#define AP_ASSOC_FIXED_BYTES 6
#define AP_HT_IE_BYTES 26
#define AP_VHT_IE_BYTES 12
#define AP_HT_CAP_SM_PS_DISABLED 0x016e
#define AP_HT_CAP_SM_PS_STATIC 0x0162
#define AP_VHT_MAP_TWO_STREAMS 0xfffa
#define AP_ALL_RATES 0xff
#define AP_LEGACY_RATES 0x15
#define AP_BSSID_BYTE 0x11
#define AP_ASSOC_STEPS 2
#define AP_LEAVE_STEPS 3

static const u8 ap_rates_ie[] = { 0x8c, 0x12, 0x98, 0x24, 0xb0, 0x48, 0x60, 0x6c };

static u8 *put_ie(u8 *at, u8 id, const u8 *data, u8 len)
{
	at[0] = id;
	at[1] = len;
	memcpy(at + 2, data, len);
	return at + 2 + len;
}

/* A frame of the AP `bssid`: management header, the fixed fields of its type, then rates and optionally HT / VHT. */
static size_t build_ap_frame(u8 *buf, u8 fc0, u8 bssid_byte, u16 ht_cap_info, bool vht)
{
	u8 ht_ie[AP_HT_IE_BYTES] = { 0 };
	u8 vht_ie[AP_VHT_IE_BYTES] = { 0 };
	u8 *at = buf;
	u32 fixed = fc0 == AP_FC_ASSOC_RESP ? AP_ASSOC_FIXED_BYTES : AP_BEACON_FIXED_BYTES;

	zero(buf, AP_HEADER_BYTES + fixed);
	buf[0] = fc0;
	memset(buf + AP_BSSID_OFFSET, bssid_byte, ETH_ALEN);
	at += AP_HEADER_BYTES + fixed;
	at = put_ie(at, WLAN_EID_SUPP_RATES, ap_rates_ie, sizeof(ap_rates_ie));
	if (ht_cap_info) {
		ht_ie[0] = ht_cap_info & 0xff;
		ht_ie[1] = ht_cap_info >> 8;
		ht_ie[2] = 0x17;
		ht_ie[3] = ht_ie[4] = ht_ie[5] = ht_ie[6] = 0xff;
		at = put_ie(at, WLAN_EID_HT_CAPABILITY, ht_ie, sizeof(ht_ie));
	}
	if (vht) {
		vht_ie[4] = AP_VHT_MAP_TWO_STREAMS & 0xff;
		vht_ie[5] = AP_VHT_MAP_TWO_STREAMS >> 8;
		at = put_ie(at, WLAN_EID_VHT_CAPABILITY, vht_ie, sizeof(vht_ie));
	}
	return at - buf;
}

static struct ieee80211_hw *ap_hw(void)
{
	struct ieee80211_hw *hw;

	zero(&fake, sizeof(fake));
	hw = ieee80211_alloc_hw(64, &fake_ops);
	hw->sta_data_size = 32;
	hw->txq_data_size = 32;
	hw->chanctx_data_size = 32;
	hw->wiphy->bands[NL80211_BAND_5GHZ] = &ap_band_5ghz;
	ieee80211_register_hw(hw);
	lkpi80211_set_upcalls(hw, &upcalls, NULL);
	return hw;
}

static void ap_join(struct ieee80211_hw *hw, u8 bssid_byte, const u8 *frame, size_t len)
{
	u64 to_none[5] = { MACPLAN_OP_START, MACPLAN_OP_ADD_INTERFACE, MACPLAN_OP_ADD_CHANCTX,
			   MACPLAN_OP_ASSIGN_VIF_CHANCTX, MACPLAN_OP_STA_STATE | (IEEE80211_STA_NONE << MACPLAN_ARG_SHIFT) };
	u64 to_assoc[AP_ASSOC_STEPS] = { MACPLAN_OP_STA_STATE | (IEEE80211_STA_AUTH << MACPLAN_ARG_SHIFT),
					 MACPLAN_OP_STA_STATE | (IEEE80211_STA_ASSOC << MACPLAN_ARG_SHIFT) };
	u8 bssid[ETH_ALEN];
	struct lkpi80211_state st;

	memset(bssid, bssid_byte, ETH_ALEN);
	lkpi80211_set_bssid(hw, bssid);
	lkpi80211_state_get(hw, &st);
	if (!st.started)
		check(lkpi80211_apply(hw, to_none, 5) == 0, "ap caps: joined to NONE");
	else
		check(lkpi80211_apply(hw, to_none + 4, 1) == 0, "ap caps: station added again");
	if (frame)
		lkpi80211_note_ap_frame(hw, frame, len);
	check(lkpi80211_apply(hw, to_assoc, AP_ASSOC_STEPS) == 0, "ap caps: station reached ASSOC");
}

static void ap_leave(struct ieee80211_hw *hw)
{
	u64 down[AP_LEAVE_STEPS] = { MACPLAN_OP_STA_STATE | (IEEE80211_STA_AUTH << MACPLAN_ARG_SHIFT),
				     MACPLAN_OP_STA_STATE | (IEEE80211_STA_NONE << MACPLAN_ARG_SHIFT),
				     MACPLAN_OP_STA_STATE | (IEEE80211_STA_NOTEXIST << MACPLAN_ARG_SHIFT) };

	check(lkpi80211_apply(hw, down, AP_LEAVE_STEPS) == 0, "ap caps: station removed");
}

static void ap_caps_paths(void)
{
	u8 frame[128];
	struct ieee80211_hw *hw;
	size_t len;

	hw = ap_hw();
	len = build_ap_frame(frame, AP_FC_BEACON, AP_BSSID_BYTE, AP_HT_CAP_SM_PS_DISABLED, true);
	ap_join(hw, AP_BSSID_BYTE, frame, len);
	check(fake.assoc_ht && fake.assoc_vht, "ap caps: HT and VHT of the beacon reach the driver");
	check(fake.assoc_rates == AP_ALL_RATES, "ap caps: all rates of the AP the radio has, not only the mandatory ones");
	check(fake.assoc_nss == 2, "ap caps: two spatial streams");
	check(fake.assoc_bw == IEEE80211_STA_RX_BW_20, "ap caps: bandwidth stays at the 20 MHz channel context");
	check(fake.assoc_smps == IEEE80211_SMPS_OFF, "ap caps: SM power save disabled");
	check(fake.assoc_mask0 == 0xff && fake.assoc_mask2 == 0, "ap caps: MCS mask limited to what the radio can send");

	/* Leaving and joining an AP the stack heard nothing from: nothing of the previous AP may stay. */
	ap_leave(hw);
	ap_join(hw, AP_BSSID_BYTE + 1, NULL, 0);
	check(!fake.assoc_ht && !fake.assoc_vht, "ap caps: no HT/VHT of a previous AP");
	check(fake.assoc_rates == AP_LEGACY_RATES && fake.assoc_nss == 1, "ap caps: without frames the peer is legacy");
	ieee80211_unregister_hw(hw);
	ieee80211_free_hw(hw);

	hw = ap_hw();
	len = build_ap_frame(frame, AP_FC_BEACON, AP_BSSID_BYTE + 2, AP_HT_CAP_SM_PS_DISABLED, true);
	ap_join(hw, AP_BSSID_BYTE, frame, len);
	check(!fake.assoc_ht && !fake.assoc_vht && fake.assoc_rates == AP_LEGACY_RATES, "ap caps: frames of another BSSID are ignored");
	ieee80211_unregister_hw(hw);
	ieee80211_free_hw(hw);

	hw = ap_hw();
	len = build_ap_frame(frame, AP_FC_ASSOC_RESP, AP_BSSID_BYTE, AP_HT_CAP_SM_PS_STATIC, false);
	ap_join(hw, AP_BSSID_BYTE, frame, len);
	check(fake.assoc_ht && !fake.assoc_vht, "ap caps: an association response without VHT gives an HT peer");
	check(fake.assoc_nss == 2, "ap caps: an HT peer without VHT has the streams of its MCS mask, not 8");
	check(fake.assoc_smps == IEEE80211_SMPS_STATIC, "ap caps: static SM power save is passed on");
	ieee80211_unregister_hw(hw);
	ieee80211_free_hw(hw);
}

int main_entry(void)
{
	struct ieee80211_hw *hw = ieee80211_alloc_hw(64, &fake_ops);
	u32 pool_before = lkpi_skb_free_count();

	check(hw != NULL, "hw allocated");
	hw->sta_data_size = 32;
	check(ieee80211_register_hw(hw) == 0, "hw registered");
	lkpi80211_set_upcalls(hw, &upcalls, NULL);
	skb_pool();
	bare_driver();
	refusals(hw);
	ieee80211_unregister_hw(hw);
	ieee80211_free_hw(hw);

	hw = ieee80211_alloc_hw(64, &fake_ops);
	hw->sta_data_size = 32;
	hw->txq_data_size = 32;
	hw->chanctx_data_size = 32;
	hw->wiphy->bands[NL80211_BAND_2GHZ] = &scan_band_2ghz;
	hw->wiphy->bands[NL80211_BAND_5GHZ] = &scan_band_5ghz;
	check(ieee80211_register_hw(hw) == 0, "second hw registered");
	lkpi80211_set_upcalls(hw, &upcalls, NULL);
	upcall_paths(hw);
	upcall_guards(hw);
	ieee80211_unregister_hw(hw);
	ieee80211_free_hw(hw);
	mgmt_txq_routing();
	tx_sequence();
	legacy_driver();
	ap_caps_paths();

	zero(&fake, sizeof(fake));
	rx_seen = tx_acked = tx_dropped = scan_done_seen = 0;
	hw = ieee80211_alloc_hw(64, &fake_ops);
	ieee80211_register_hw(hw);
	lkpi80211_set_upcalls(hw, &upcalls, NULL);
	replay(hw);
	ieee80211_unregister_hw(hw);
	ieee80211_free_hw(hw);
	check(lkpi_skb_free_count() == pool_before, "no skb leaked over the whole run");
	check(work_hold_depth == 0, "every op released the work scheduler again");
	out_num("checks=", checks);
	out_num("failures=", failures);
	return failures ? 1 : 0;
}

void _start(void)
{
	sys3(SYS_EXIT, main_entry(), 0, 0);
	for (;;)
		;
}
