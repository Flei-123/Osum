#include "wifi.h"
#include <linux/ieee80211.h>

#define KEY_CIPHER_CCMP 0x000FAC04
#define KEY_MAX_INDEX 3
#define KEY_BYTES 16
#define EDCA_CW_MIN 15
#define EDCA_CW_MAX 1023
#define EDCA_AIFS 2
#define FLUSH_ALL_QUEUES 0xFFFFFFFFu
#define DEFAULT_BEACON_INT 100
#define DEFAULT_DTIM_PERIOD 1
#define BITRATE_1M 10
#define BITRATE_2M 20
#define BITRATE_5M5 55
#define BITRATE_11M 110
#define BITRATE_6M 60
#define BITRATE_12M 120
#define BITRATE_24M 240
#define AP_STA_RX_NSS 1
#define FILTER_UNHANDLED_BIT (1u << 31)

static int op_start(struct lkpi_wifi_hw *w)
{
	int rc;

	if (w->state.started)
		return LKPI80211_EPROTO;
	rc = w->ops->start(&w->hw);
	if (!rc)
		w->state.started = 1;
	return rc;
}

static int op_stop(struct lkpi_wifi_hw *w)
{
	if (!w->state.started || w->state.iface)
		return LKPI80211_EPROTO;
	w->ops->stop(&w->hw, false);
	w->state.started = 0;
	return 0;
}

static int conf_tx_default(struct lkpi_wifi_hw *w, u16 ac)
{
	struct ieee80211_tx_queue_params params = { .txop = 0, .cw_min = EDCA_CW_MIN, .cw_max = EDCA_CW_MAX, .aifs = EDCA_AIFS };

	if (!w->ops->conf_tx)
		return 0;
	return w->ops->conf_tx(&w->hw, &w->vif.vif, 0, ac, &params);
}

static int set_default_edca(struct lkpi_wifi_hw *w)
{
	u16 ac;
	int rc;

	for (ac = 0; ac < IEEE80211_NUM_ACS; ac++) {
		rc = conf_tx_default(w, ac);
		if (rc)
			return rc;
	}
	return 0;
}

static void configure_filter(struct lkpi_wifi_hw *w)
{
	/* There is no IP stack join list to hand over (mc_list stays empty), so ask for all multicast. iwlmvm only sets
	 * pass_all when FIF_ALLMULTI is in changed_flags; without it the firmware filter has zero addresses and drops every
	 * multicast frame, e.g. mDNS answers on 224.0.0.251 (printer discovery found nothing on Wi-Fi). */
	unsigned int total_flags = FIF_ALLMULTI | FILTER_UNHANDLED_BIT;
	u64 multicast = 0;

	if (!w->ops->configure_filter)
		return;
	if (w->ops->prepare_multicast)
		multicast = w->ops->prepare_multicast(&w->hw, &w->mc_list);
	w->ops->configure_filter(&w->hw, FIF_ALLMULTI, &total_flags, multicast);
	if (total_flags & FILTER_UNHANDLED_BIT)
		_printk("lkpi: configure_filter left the unhandled flag set\n");
}

static int op_add_interface(struct lkpi_wifi_hw *w)
{
	int rc;

	if (!w->state.started || w->state.iface)
		return LKPI80211_EPROTO;
	w->vif.vif.type = NL80211_IFTYPE_STATION;
	rc = w->ops->add_interface(&w->hw, &w->vif.vif);
	if (rc)
		return rc;
	w->state.iface = 1;
	configure_filter(w);
	return set_default_edca(w);
}

static int op_remove_interface(struct lkpi_wifi_hw *w)
{
	if (!w->state.iface || w->state.sta_state != IEEE80211_STA_NOTEXIST || w->state.chanctx)
		return LKPI80211_EPROTO;
	w->ops->remove_interface(&w->hw, &w->vif.vif);
	memset(w->vif.priv, 0, sizeof(w->vif.priv));
	w->state.iface = 0;
	return 0;
}

/* Bands a full scan covers. 6 GHz is left out on purpose: mac80211 only scans it with the cfg80211
 * 6 GHz parameters (co-located AP list, PSC rules), which the shim does not build; AX201 has no 6 GHz. */
static const enum nl80211_band scan_bands[] = { NL80211_BAND_2GHZ, NL80211_BAND_5GHZ };

static void add_band_channels(struct cfg80211_scan_request *req, struct ieee80211_supported_band *band)
{
	int i;

	for (i = 0; band && i < band->n_channels && req->n_channels < LKPI_SCAN_CHANNELS; i++) {
		if (band->channels[i].flags & IEEE80211_CHAN_DISABLED)
			continue;
		req->channels[req->n_channels++] = &band->channels[i];
	}
}

/* Like mac80211 with SINGLE_SCAN_ON_ALL_BANDS (iwlmvm sets it): one request over every enabled channel.
 * Scanning only 2.4 GHz hid every 5 GHz network, e.g. most phone hotspots. */
static void fill_scan_request(struct lkpi_wifi_hw *w)
{
	struct cfg80211_scan_request *req = &w->scan.request.req;
	unsigned int b;

	memset(&w->scan, 0, sizeof(w->scan));
	req->wiphy = w->wiphy;
	req->wdev = &w->wdev;
	for (b = 0; b < sizeof(scan_bands) / sizeof(scan_bands[0]); b++)
		add_band_channels(req, w->wiphy->bands[scan_bands[b]]);
}

static void (*scan_prepare_hook)(struct ieee80211_hw *hw, struct ieee80211_scan_request *req);

void lkpi_wifi_set_scan_prepare_hook(void (*hook)(struct ieee80211_hw *hw, struct ieee80211_scan_request *req))
{
	scan_prepare_hook = hook;
}

static int op_hw_scan(struct lkpi_wifi_hw *w)
{
	int rc;

	if (!w->state.iface || w->state.scanning)
		return LKPI80211_EPROTO;
	if (!w->ops->hw_scan)
		return LKPI80211_ENOSYS;
	fill_scan_request(w);
	/* With a channel context assigned the radio is joined; the driver already tuned it. */
	if (scan_prepare_hook && !w->state.chanctx)
		scan_prepare_hook(&w->hw, &w->scan.request);
	rc = w->ops->hw_scan(&w->hw, &w->vif.vif, &w->scan.request);
	lkpi_diag.scan_start++;
	lkpi_diag.scan_channels = w->scan.request.req.n_channels;
	lkpi_diag.scan_rc = rc;
	if (!rc)
		w->state.scanning = 1;
	lkpi_diag_report(&w->hw, "scan-start");
	return rc;
}

static int op_cancel_hw_scan(struct lkpi_wifi_hw *w)
{
	if (!w->state.scanning)
		return LKPI80211_EPROTO;
	if (w->ops->cancel_hw_scan)
		w->ops->cancel_hw_scan(&w->hw, &w->vif.vif);
	w->state.scanning = 0;
	return 0;
}

static struct ieee80211_channel *find_join_channel(struct lkpi_wifi_hw *w)
{
	struct ieee80211_channel *first = NULL;
	int b, i;

	for (b = 0; b < NUM_NL80211_BANDS; b++) {
		struct ieee80211_supported_band *band = w->wiphy->bands[b];

		for (i = 0; band && i < band->n_channels; i++) {
			if (band->channels[i].flags & IEEE80211_CHAN_DISABLED)
				continue;
			if (band->channels[i].hw_value == w->join_channel)
				return &band->channels[i];
			if (!first)
				first = &band->channels[i];
		}
	}
	return first;
}

static int fill_chanctx(struct lkpi_wifi_hw *w)
{
	struct ieee80211_chanctx_conf *ctx = &w->chanctx.ctx;
	struct ieee80211_channel *chan = find_join_channel(w);

	if (!chan)
		return 0;
	ctx->def.chan = chan;
	ctx->def.center_freq1 = chan->center_freq;
	ctx->def.width = NL80211_CHAN_WIDTH_20_NOHT;
	ctx->min_def = ctx->def;
	ctx->rx_chains_static = 1;
	ctx->rx_chains_dynamic = 1;
	w->join_band = chan->band;
	w->vif.vif.bss_conf.chanreq.oper = ctx->def;
	return 0;
}

static int op_add_chanctx(struct lkpi_wifi_hw *w)
{
	int rc = 0;

	if (!w->state.iface || w->state.chanctx)
		return LKPI80211_EPROTO;
	rc = fill_chanctx(w);
	if (rc)
		return rc;
	memset(w->chanctx.priv, 0, sizeof(w->chanctx.priv));
	if (w->ops->add_chanctx)
		rc = w->ops->add_chanctx(&w->hw, &w->chanctx.ctx);
	if (!rc)
		w->state.chanctx = 1;
	return rc;
}

static int op_remove_chanctx(struct lkpi_wifi_hw *w)
{
	if (!w->state.chanctx || w->state.assigned)
		return LKPI80211_EPROTO;
	if (w->ops->remove_chanctx)
		w->ops->remove_chanctx(&w->hw, &w->chanctx.ctx);
	memset(w->chanctx.priv, 0, sizeof(w->chanctx.priv));
	w->state.chanctx = 0;
	return 0;
}

static int op_assign(struct lkpi_wifi_hw *w)
{
	int rc = 0;

	if (!w->state.chanctx || w->state.assigned)
		return LKPI80211_EPROTO;
	w->vif.vif.bss_conf.chanctx_conf = &w->chanctx.ctx;
	w->vif.vif.bss_conf.beacon_int = DEFAULT_BEACON_INT;
	if (w->ops->assign_vif_chanctx)
		rc = w->ops->assign_vif_chanctx(&w->hw, &w->vif.vif, &w->vif.vif.bss_conf, &w->chanctx.ctx);
	if (!rc)
		w->state.assigned = 1;
	return rc;
}

static int op_unassign(struct lkpi_wifi_hw *w)
{
	if (!w->state.assigned || w->state.sta_state != IEEE80211_STA_NOTEXIST)
		return LKPI80211_EPROTO;
	if (w->ops->unassign_vif_chanctx)
		w->ops->unassign_vif_chanctx(&w->hw, &w->vif.vif, &w->vif.vif.bss_conf, &w->chanctx.ctx);
	w->vif.vif.bss_conf.chanctx_conf = NULL;
	w->state.assigned = 0;
	return 0;
}

static bool rate_is_mandatory(enum nl80211_band band, u16 bitrate)
{
	if (band == NL80211_BAND_2GHZ)
		return bitrate == BITRATE_1M || bitrate == BITRATE_2M || bitrate == BITRATE_5M5 || bitrate == BITRATE_11M;
	return bitrate == BITRATE_6M || bitrate == BITRATE_12M || bitrate == BITRATE_24M;
}

static u32 mandatory_rates(const struct ieee80211_supported_band *sband)
{
	u32 rates = 0;
	int i;

	if (!sband)
		return 0;
	for (i = 0; i < sband->n_bitrates; i++)
		if (rate_is_mandatory(sband->band, sband->bitrates[i].bitrate))
			rates |= BIT(i);
	return rates;
}

static void init_ap_sta(struct lkpi_wifi_hw *w)
{
	struct ieee80211_link_sta *link = &w->sta.sta.deflink;

	memset(link->supp_rates, 0, sizeof(link->supp_rates));
	memset(&link->ht_cap, 0, sizeof(link->ht_cap));
	memset(&link->vht_cap, 0, sizeof(link->vht_cap));
	link->smps_mode = IEEE80211_SMPS_OFF;
	link->rx_nss = AP_STA_RX_NSS;
	link->supp_rates[w->join_band] = mandatory_rates(w->wiphy->bands[w->join_band]);
}

static void reset_sta_state(struct lkpi_wifi_hw *w)
{
	lkpi_txq_reset(w);
	memset(w->sta.priv, 0, sizeof(w->sta.priv));
}

static int op_sta_state(struct lkpi_wifi_hw *w, u64 arg)
{
	u32 old = w->state.sta_state;
	int rc;

	if (arg > IEEE80211_STA_AUTHORIZED || !w->state.assigned)
		return LKPI80211_EPROTO;
	if (arg != old + 1 && arg + 1 != old)
		return LKPI80211_EPROTO;
	if (old == IEEE80211_STA_NOTEXIST) {
		reset_sta_state(w);
		init_ap_sta(w);
	}
	if (old == IEEE80211_STA_AUTH && arg == IEEE80211_STA_ASSOC)
		lkpi_apcaps_apply(w);
	rc = w->ops->sta_state(&w->hw, &w->vif.vif, &w->sta.sta, old, arg);
	_printk("lkpi: sta_state %u->%u rc %d\n", (unsigned int)old, (unsigned int)arg, rc);
	if (!rc) {
		w->state.sta_state = arg;
		if (arg == IEEE80211_STA_NOTEXIST) {
			reset_sta_state(w);
			memset(&w->staged_pairwise, 0, sizeof(w->staged_pairwise));
			memset(&w->staged_group, 0, sizeof(w->staged_group));
		}
	}
	return rc;
}

static int op_prep_tx(struct lkpi_wifi_hw *w, bool complete)
{
	struct ieee80211_prep_tx_info info = { 0 };

	if (!w->state.assigned)
		return LKPI80211_EPROTO;
	if (complete && w->ops->mgd_complete_tx)
		w->ops->mgd_complete_tx(&w->hw, &w->vif.vif, &info);
	if (!complete && w->ops->mgd_prepare_tx)
		w->ops->mgd_prepare_tx(&w->hw, &w->vif.vif, &info);
	return 0;
}

static int op_bss_info(struct lkpi_wifi_hw *w, u64 arg)
{
	u64 changed = 0;

	if (!w->state.assigned)
		return LKPI80211_EPROTO;
	if (arg == MACPLAN_BSS_BSSID) {
		changed = BSS_CHANGED_BSSID;
		w->vif.vif.bss_conf.dtim_period = DEFAULT_DTIM_PERIOD;
	} else if (arg == MACPLAN_BSS_QOS) {
		changed = BSS_CHANGED_QOS;
		w->vif.vif.bss_conf.qos = true;
	} else
		return LKPI80211_EINVAL;
	if (w->ops->link_info_changed)
		w->ops->link_info_changed(&w->hw, &w->vif.vif, &w->vif.vif.bss_conf, changed);
	else if (w->ops->bss_info_changed)
		w->ops->bss_info_changed(&w->hw, &w->vif.vif, &w->vif.vif.bss_conf, changed);
	return 0;
}

static int op_vif_cfg(struct lkpi_wifi_hw *w)
{
	if (!w->state.assigned)
		return LKPI80211_EPROTO;
	w->vif.vif.cfg.assoc = w->state.sta_state >= IEEE80211_STA_ASSOC;
	if (w->ops->vif_cfg_changed)
		w->ops->vif_cfg_changed(&w->hw, &w->vif.vif, BSS_CHANGED_ASSOC);
	else if (w->ops->bss_info_changed)
		w->ops->bss_info_changed(&w->hw, &w->vif.vif, &w->vif.vif.bss_conf, BSS_CHANGED_ASSOC);
	return 0;
}

static int op_conf_tx(struct lkpi_wifi_hw *w, u64 arg)
{
	if (arg >= IEEE80211_NUM_ACS || !w->state.assigned)
		return LKPI80211_EPROTO;
	return conf_tx_default(w, arg);
}

int lkpi80211_stage_key(struct ieee80211_hw *hw, bool pairwise, u8 keyidx, const u8 *key, u8 len)
{
	struct lkpi_wifi_hw *w;
	struct lkpi_key_stage *stage;

	if (!hw || !key || !len || len > LKPI_KEY_DATA_MAX || keyidx > KEY_MAX_INDEX)
		return LKPI80211_EINVAL;
	w = lkpi_wifi_of(hw);
	stage = pairwise ? &w->staged_pairwise : &w->staged_group;
	memset(stage, 0, sizeof(*stage));
	memcpy(stage->key, key, len);
	stage->len = len;
	stage->keyidx = (s8)keyidx;
	stage->valid = 1;
	return 0;
}

static void fill_key_conf(union lkpi_wifi_key *slot, const struct lkpi_key_stage *stage, bool pairwise)
{
	struct ieee80211_key_conf *key = &slot->conf;

	memset(slot, 0, sizeof(*slot));
	key->cipher = KEY_CIPHER_CCMP;
	key->iv_len = IEEE80211_CCMP_HDR_LEN;
	key->icv_len = IEEE80211_CCMP_MIC_LEN;
	key->link_id = -1;
	key->flags = pairwise ? IEEE80211_KEY_FLAG_PAIRWISE : 0;
	if (stage->valid) {
		key->keyidx = stage->keyidx;
		key->keylen = stage->len;
		memcpy(key->key, stage->key, stage->len);
	} else {
		key->keyidx = pairwise ? 0 : 1;
		key->keylen = KEY_BYTES;
	}
}

static int op_set_key(struct lkpi_wifi_hw *w, u64 arg)
{
	bool pairwise = arg == MACPLAN_KEY_SET_PAIRWISE || arg == MACPLAN_KEY_DEL_PAIRWISE;
	bool set = arg == MACPLAN_KEY_SET_PAIRWISE || arg == MACPLAN_KEY_SET_GROUP;
	union lkpi_wifi_key *slot = pairwise ? &w->pairwise : &w->group;
	const struct lkpi_key_stage *stage = pairwise ? &w->staged_pairwise : &w->staged_group;
	struct ieee80211_key_conf *key = &slot->conf;
	int rc;

	if (arg < MACPLAN_KEY_SET_PAIRWISE || arg > MACPLAN_KEY_DEL_GROUP || !w->ops->set_key)
		return LKPI80211_ENOSYS;
	if (set && w->state.sta_state < IEEE80211_STA_ASSOC)
		return LKPI80211_EPROTO;
	if (set == (key->cipher != 0))
		return LKPI80211_EPROTO;
	if (set)
		fill_key_conf(slot, stage, pairwise);
	rc = w->ops->set_key(&w->hw, set ? SET_KEY : DISABLE_KEY, &w->vif.vif,
				pairwise ? &w->sta.sta : NULL, key);
	_printk("lkpi: set_key %s cipher 0x%x idx %d flags 0x%x len %u sta %d staged %d rc %d\n",
		set ? "set" : "del", (unsigned int)key->cipher, (int)key->keyidx, (unsigned int)key->flags,
		(unsigned int)key->keylen, pairwise, (int)stage->valid, rc);
	if (rc) {
		if (set)
			memset(slot, 0, sizeof(*slot));
		return rc;
	}
	if (set) {
		w->state.keys++;
		return 0;
	}
	memset(slot, 0, sizeof(*slot));
	w->state.keys--;
	return 0;
}

static int op_flush(struct lkpi_wifi_hw *w)
{
	if (w->ops->flush)
		w->ops->flush(&w->hw, &w->vif.vif, FLUSH_ALL_QUEUES, false);
	return 0;
}

static int dispatch_op(struct lkpi_wifi_hw *w, u32 op, u64 arg)
{
	switch (op) {
	case MACPLAN_OP_START: return op_start(w);
	case MACPLAN_OP_STOP: return op_stop(w);
	case MACPLAN_OP_ADD_INTERFACE: return op_add_interface(w);
	case MACPLAN_OP_REMOVE_INTERFACE: return op_remove_interface(w);
	case MACPLAN_OP_HW_SCAN: return op_hw_scan(w);
	case MACPLAN_OP_CANCEL_HW_SCAN: return op_cancel_hw_scan(w);
	case MACPLAN_OP_ADD_CHANCTX: return op_add_chanctx(w);
	case MACPLAN_OP_REMOVE_CHANCTX: return op_remove_chanctx(w);
	case MACPLAN_OP_ASSIGN_VIF_CHANCTX: return op_assign(w);
	case MACPLAN_OP_UNASSIGN_VIF_CHANCTX: return op_unassign(w);
	case MACPLAN_OP_STA_STATE: return op_sta_state(w, arg);
	case MACPLAN_OP_MGD_PREPARE_TX: return op_prep_tx(w, false);
	case MACPLAN_OP_MGD_COMPLETE_TX: return op_prep_tx(w, true);
	case MACPLAN_OP_BSS_INFO_CHANGED: return op_bss_info(w, arg);
	case MACPLAN_OP_VIF_CFG_CHANGED: return op_vif_cfg(w);
	case MACPLAN_OP_CONF_TX: return op_conf_tx(w, arg);
	case MACPLAN_OP_SET_KEY: return op_set_key(w, arg);
	case MACPLAN_OP_FLUSH: return op_flush(w);
	}
	return LKPI80211_EINVAL;
}

/* An op runs like a mac80211 call with the wiphy mutex held: it waits for a wiphy work that parked half done, and no
 * work item may start while it waits for the firmware. The lock comes first: the parked work may need new items to end. */
static void op_enter(struct lkpi_wifi_hw *w)
{
	wiphy_lock(w->wiphy);
	lkpi_work_hold();
}

static void op_leave(struct lkpi_wifi_hw *w)
{
	lkpi_work_release();
	wiphy_unlock(w->wiphy);
}

int lkpi_wifi_op(struct lkpi_wifi_hw *w, u32 op, u64 arg)
{
	int rc;

	if (lkpi_wifi_plan_stale_swallows(w, op))
		return 0;
	op_enter(w);
	rc = dispatch_op(w, op, arg);
	op_leave(w);
	return rc;
}

/* Ends a restart for the driver (iwlmvm: iwl_mvm_restart_complete clears its in-restart flag and re-sends the quotas);
 * not a plan op, so only the restart service calls it. Held like an op: it sends firmware commands. */
void lkpi_wifi_reconfig_complete(struct lkpi_wifi_hw *w)
{
	if (!w->ops->reconfig_complete)
		return;
	op_enter(w);
	w->ops->reconfig_complete(&w->hw, IEEE80211_RECONFIG_TYPE_RESTART);
	op_leave(w);
}

/* One op from the OS wlan stack. After a firmware error that stack only retries ops and stops calling rx_take, the
 * other place that runs the restart service, so the restart the driver asked for must also start here. */
int lkpi80211_op(struct ieee80211_hw *hw, u32 op, u64 arg)
{
	lkpi80211_restart_service(hw);
	return lkpi_wifi_op(lkpi_wifi_of(hw), op, arg);
}

int lkpi80211_apply(struct ieee80211_hw *hw, const u64 *ops, u32 count)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);
	u32 i;
	int rc;

	if (!w->state.registered)
		return LKPI80211_EPROTO;
	lkpi80211_restart_service(hw);
	for (i = 0; i < count; i++) {
		rc = lkpi_wifi_op(w, ops[i] & MACPLAN_OP_MASK, ops[i] >> MACPLAN_ARG_SHIFT);
		if (rc)
			return rc;
	}
	return 0;
}
