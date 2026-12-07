#include "wifi.h"

#define RESTART_ATTEMPTS 3

static bool swallowed_when_stale(u32 op)
{
	switch (op) {
	case MACPLAN_OP_CANCEL_HW_SCAN:
	case MACPLAN_OP_UNASSIGN_VIF_CHANCTX:
	case MACPLAN_OP_REMOVE_CHANCTX:
	case MACPLAN_OP_STA_STATE:
	case MACPLAN_OP_MGD_PREPARE_TX:
	case MACPLAN_OP_MGD_COMPLETE_TX:
	case MACPLAN_OP_BSS_INFO_CHANGED:
	case MACPLAN_OP_VIF_CFG_CHANGED:
	case MACPLAN_OP_CONF_TX:
	case MACPLAN_OP_SET_KEY:
		return true;
	}
	return false;
}

bool lkpi_wifi_plan_stale_swallows(struct lkpi_wifi_hw *w, u32 op)
{
	if (!w->plan_stale)
		return false;
	if (op == MACPLAN_OP_HW_SCAN || op == MACPLAN_OP_ADD_CHANCTX) {
		w->plan_stale = 0;
		return false;
	}
	return swallowed_when_stale(op);
}

void lkpi_wifi_restart_request(struct lkpi_wifi_hw *w)
{
	w->restart_pending = 1;
}

static void drop_keys(struct lkpi_wifi_hw *w)
{
	if (w->pairwise.conf.cipher)
		lkpi_wifi_op(w, MACPLAN_OP_SET_KEY, MACPLAN_KEY_DEL_PAIRWISE);
	if (w->group.conf.cipher)
		lkpi_wifi_op(w, MACPLAN_OP_SET_KEY, MACPLAN_KEY_DEL_GROUP);
	memset(&w->pairwise, 0, sizeof(w->pairwise));
	memset(&w->group, 0, sizeof(w->group));
	memset(&w->staged_pairwise, 0, sizeof(w->staged_pairwise));
	memset(&w->staged_group, 0, sizeof(w->staged_group));
	w->state.keys = 0;
}

static void drop_station(struct lkpi_wifi_hw *w)
{
	while (w->state.sta_state > IEEE80211_STA_NOTEXIST) {
		u32 old = w->state.sta_state;

		lkpi_wifi_op(w, MACPLAN_OP_STA_STATE, old - 1);
		w->state.sta_state = old - 1;
	}
}

static void tear_down(struct lkpi_wifi_hw *w)
{
	if (w->state.scanning)
		lkpi_wifi_op(w, MACPLAN_OP_CANCEL_HW_SCAN, 0);
	drop_keys(w);
	drop_station(w);
	if (w->state.assigned)
		lkpi_wifi_op(w, MACPLAN_OP_UNASSIGN_VIF_CHANCTX, 0);
	if (w->state.chanctx)
		lkpi_wifi_op(w, MACPLAN_OP_REMOVE_CHANCTX, 0);
	if (w->state.iface)
		lkpi_wifi_op(w, MACPLAN_OP_REMOVE_INTERFACE, 0);
	if (w->state.started)
		lkpi_wifi_op(w, MACPLAN_OP_STOP, 0);
}

static void reset_objects(struct lkpi_wifi_hw *w)
{
	lkpi_txq_reset(w);
	memset(w->sta.priv, 0, sizeof(w->sta.priv));
	memset(w->chanctx.priv, 0, sizeof(w->chanctx.priv));
	w->vif.vif.bss_conf.chanctx_conf = NULL;
	w->vif.vif.cfg.assoc = false;
	w->state.scanning = 0;
	w->state.assigned = 0;
	w->state.chanctx = 0;
}

static int bring_up(struct lkpi_wifi_hw *w)
{
	int rc = lkpi_wifi_op(w, MACPLAN_OP_START, 0);

	if (rc)
		return rc;
	return lkpi_wifi_op(w, MACPLAN_OP_ADD_INTERFACE, 0);
}

int lkpi80211_restart_service(struct ieee80211_hw *hw)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);
	int rc;

	if (!w->restart_pending)
		return 0;
	w->restart_pending = 0;
	tear_down(w);
	reset_objects(w);
	w->plan_stale = 1;
	rc = bring_up(w);
	_printk("lkpi: restart attempt %u rc %d\n", (unsigned int)w->restart_failures + 1, rc);
	if (rc && ++w->restart_failures < RESTART_ATTEMPTS)
		w->restart_pending = 1;
	if (!rc)
		w->restart_failures = 0;
	return 1;
}
