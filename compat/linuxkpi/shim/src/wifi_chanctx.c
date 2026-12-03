#include "wifi.h"

static int apply_channel(struct ieee80211_hw *hw, struct ieee80211_chanctx_conf *ctx)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);

	hw->conf.radar_enabled = ctx->radar_enabled;
	hw->conf.flags &= ~IEEE80211_CONF_IDLE;
	hw->conf.chandef = ctx->def;
	if (!w->ops->config)
		return 0;
	return w->ops->config(hw, IEEE80211_CONF_CHANGE_CHANNEL | IEEE80211_CONF_CHANGE_IDLE);
}

int ieee80211_emulate_add_chanctx(struct ieee80211_hw *hw, struct ieee80211_chanctx_conf *ctx)
{
	return apply_channel(hw, ctx);
}

void ieee80211_emulate_remove_chanctx(struct ieee80211_hw *hw, struct ieee80211_chanctx_conf *ctx)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);

	(void)ctx;
	hw->conf.radar_enabled = false;
	hw->conf.flags |= IEEE80211_CONF_IDLE;
	if (w->ops->config)
		w->ops->config(hw, IEEE80211_CONF_CHANGE_IDLE);
}

void ieee80211_emulate_change_chanctx(struct ieee80211_hw *hw, struct ieee80211_chanctx_conf *ctx, u32 changed)
{
	(void)changed;
	apply_channel(hw, ctx);
}

int ieee80211_emulate_switch_vif_chanctx(struct ieee80211_hw *hw, struct ieee80211_vif_chanctx_switch *vifs,
					 int n_vifs, enum ieee80211_chanctx_switch_mode mode)
{
	(void)mode;
	if (n_vifs < 1)
		return -EINVAL;
	return apply_channel(hw, vifs[0].new_ctx);
}
