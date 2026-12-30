#include "wifi.h"

static struct ieee80211_hw *registered_hw;

struct ieee80211_hw *lkpi_wifi_registered_hw(void)
{
	return registered_hw;
}

struct lkpi_wifi_hw *lkpi_wifi_of(const struct ieee80211_hw *hw)
{
	return (struct lkpi_wifi_hw *)hw;
}

struct lkpi_wifi_hw *lkpi_wifi_of_vif(const struct ieee80211_vif *vif)
{
	return container_of(vif, struct lkpi_wifi_hw, vif.vif);
}

struct lkpi_wifi_hw *lkpi_wifi_of_sta(const struct ieee80211_sta *sta)
{
	return container_of(sta, struct lkpi_wifi_hw, sta.sta);
}

static void lkpi_wifi_release(struct lkpi_wifi_hw *w)
{
	kfree(w->priv);
	kfree(w->wiphy);
	kfree(w);
}

struct ieee80211_hw *ieee80211_alloc_hw_nm(size_t priv_data_len, const struct ieee80211_ops *ops, const char *requested_name)
{
	struct lkpi_wifi_hw *w;

	if (!ops || priv_data_len > LKPI_WIFI_PRIV_MAX)
		return NULL;
	w = kzalloc(sizeof(*w), GFP_KERNEL);
	if (!w)
		return NULL;
	w->used = 1;
	w->ops = ops;
	w->priv = kzalloc(priv_data_len, GFP_KERNEL);
	w->wiphy = kzalloc(sizeof(*w->wiphy) + sizeof(struct ieee80211_hw *), GFP_KERNEL);
	if (!w->priv || !w->wiphy) {
		lkpi_wifi_release(w);
		return NULL;
	}
	mutex_init(&w->wiphy->mtx);
	*(struct ieee80211_hw **)w->wiphy->priv = &w->hw;
	w->hw.wiphy = w->wiphy;
	w->wdev.wiphy = w->wiphy;
	w->hw.priv = w->priv;
	w->hw.queues = 1;
	w->vif.vif.bss_conf.vif = &w->vif.vif;
	w->vif.vif.link_conf[0] = &w->vif.vif.bss_conf;
	w->sta.sta.link[0] = &w->sta.sta.deflink;
	w->sta.sta.deflink.sta = &w->sta.sta;
	return &w->hw;
}

void ieee80211_free_hw(struct ieee80211_hw *hw)
{
	if (!hw)
		return;
	lkpi_txq_release(lkpi_wifi_of(hw));
	lkpi_wifi_release(lkpi_wifi_of(hw));
}

int ieee80211_register_hw(struct ieee80211_hw *hw)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);

	if (w->state.registered)
		return LKPI80211_EINVAL;
	if (hw->vif_data_size > LKPI_WIFI_OBJ_PRIV_MAX || hw->sta_data_size > LKPI_WIFI_OBJ_PRIV_MAX ||
	    hw->chanctx_data_size > LKPI_WIFI_OBJ_PRIV_MAX)
		return LKPI80211_EINVAL;
	if (!w->ops->start || !w->ops->stop || !w->ops->add_interface || !w->ops->remove_interface ||
	    !w->ops->sta_state || !w->ops->tx)
		return LKPI80211_EINVAL;
	if (lkpi_txq_attach(w))
		return LKPI80211_EINVAL;
	w->state.registered = 1;
	if (!registered_hw)
		registered_hw = hw;
	return 0;
}

void ieee80211_unregister_hw(struct ieee80211_hw *hw)
{
	lkpi_wifi_of(hw)->state.registered = 0;
	if (registered_hw == hw)
		registered_hw = NULL;
}

void lkpi80211_set_bssid(struct ieee80211_hw *hw, const u8 *bssid)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);

	memcpy(w->bssid, bssid, ETH_ALEN);
	lkpi_diag_set_target(w->bssid);
	w->vif.vif.bss_conf.bssid = w->bssid;
	memcpy(w->sta.sta.addr, bssid, ETH_ALEN);
	memcpy(w->sta.sta.deflink.addr, bssid, ETH_ALEN);
}

void lkpi80211_set_upcalls(struct ieee80211_hw *hw, const struct lkpi80211_upcalls *upcalls, void *ctx)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);

	w->upcalls = *upcalls;
	w->upcall_ctx = ctx;
}

void lkpi80211_state_get(const struct ieee80211_hw *hw, struct lkpi80211_state *out)
{
	*out = lkpi_wifi_of(hw)->state;
}

/* The interface and the station are visible from add_interface / sta_state(NONE) until the shim forgets them: after a
 * firmware error the driver's start walks them here to reset its own side (see wifi_restart.c). While the restart adds
 * the interface again it stays visible too: iwlmvm looks for the vif being added and keeps its MAC id (else -EBUSY). */
void ieee80211_iterate_interfaces(struct ieee80211_hw *hw, u32 iter_flags,
				  void (*iterator)(void *data, u8 *mac, struct ieee80211_vif *vif), void *data)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);

	(void)iter_flags;
	if (w->state.iface || w->in_restart)
		iterator(data, w->vif.vif.addr, &w->vif.vif);
}

void ieee80211_iterate_active_interfaces_atomic(struct ieee80211_hw *hw, u32 iter_flags,
						void (*iterator)(void *data, u8 *mac, struct ieee80211_vif *vif),
						void *data)
{
	ieee80211_iterate_interfaces(hw, iter_flags, iterator, data);
}

void ieee80211_iterate_stations_atomic(struct ieee80211_hw *hw, void (*iterator)(void *data, struct ieee80211_sta *sta),
				       void *data)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);

	if (w->state.sta_state > IEEE80211_STA_NOTEXIST)
		iterator(data, &w->sta.sta);
}

int lkpi80211_tx(struct ieee80211_hw *hw, struct sk_buff *skb)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);
	struct ieee80211_tx_control control = { 0 };
	struct ieee80211_tx_info *info = IEEE80211_SKB_CB(skb);

	if (!w->state.started || w->restart_pending || w->plan_stale)
		return LKPI80211_EPROTO;
	memset(info, 0, sizeof(*info));
	info->band = w->join_band;
	info->control.vif = &w->vif.vif;
	lkpi_tx_assign_seq(w, skb);
	if (w->vif.vif.type == NL80211_IFTYPE_STATION && w->state.sta_state >= IEEE80211_STA_NONE &&
	    lkpi_txq_enqueue(w, skb))
		return 0;
	if (w->state.sta_state >= IEEE80211_STA_NONE)
		control.sta = &w->sta.sta;
	w->ops->tx(hw, &control, skb);
	return 0;
}
