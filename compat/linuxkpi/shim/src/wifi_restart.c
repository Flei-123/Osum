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

static void forget_keys(struct lkpi_wifi_hw *w)
{
	memset(&w->pairwise, 0, sizeof(w->pairwise));
	memset(&w->group, 0, sizeof(w->group));
	memset(&w->staged_pairwise, 0, sizeof(w->staged_pairwise));
	memset(&w->staged_group, 0, sizeof(w->staged_group));
	w->state.keys = 0;
}

/* Clears the shim's own picture of the objects. The driver already dropped its side in start (iwlmvm walks the
 * interface and the station through the iterators in iwl_mvm_restart_cleanup), so no op reaches the firmware. */
static void forget_objects(struct lkpi_wifi_hw *w)
{
	forget_keys(w);
	lkpi_txq_reset(w);
	memset(w->sta.priv, 0, sizeof(w->sta.priv));
	memset(w->chanctx.priv, 0, sizeof(w->chanctx.priv));
	w->vif.vif.bss_conf.chanctx_conf = NULL;
	w->vif.vif.cfg.assoc = false;
	w->state.scanning = 0;
	w->state.assigned = 0;
	w->state.chanctx = 0;
	w->state.sta_state = IEEE80211_STA_NOTEXIST;
	w->state.iface = 0;
}

/* Like mac80211 (ieee80211_restart_work, ieee80211_reconfig) nothing is removed from the dead firmware: stop,
 * remove_interface and sta_state(down) against it crashed the kernel (a NULL driver object read in the iwl.sh
 * joinbad VM). The interface and the station stay visible to the iterators until start returned; the OS wlan stack
 * then joins again from scratch. */
static int restart_driver(struct lkpi_wifi_hw *w)
{
	int rc;

	w->state.started = 0;
	rc = lkpi_wifi_op(w, MACPLAN_OP_START, 0);
	forget_objects(w);
	if (rc)
		return rc;
	w->in_restart = 1;
	rc = lkpi_wifi_op(w, MACPLAN_OP_ADD_INTERFACE, 0);
	w->in_restart = 0;
	if (rc) {
		/* Clears the driver's restart flags so that the next attempt starts a clean device. */
		lkpi_wifi_op(w, MACPLAN_OP_STOP, 0);
		return rc;
	}
	lkpi_wifi_reconfig_complete(w);
	return 0;
}

int lkpi80211_restart_service(struct ieee80211_hw *hw)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);
	int rc;

	if (!w->restart_pending)
		return 0;
	w->restart_pending = 0;
	w->plan_stale = 1;
	/* Linux runs the driver's error dump work long before restart_work; here it is due only when time ticks, and
	 * left for the driver's stop_sync it ran inside start and faulted on the half-stopped device. */
	lkpi_time_tick();
	rc = restart_driver(w);
	_printk("lkpi: restart attempt %u rc %d\n", (unsigned int)w->restart_failures + 1, rc);
	if (rc && ++w->restart_failures < RESTART_ATTEMPTS)
		w->restart_pending = 1;
	if (!rc)
		w->restart_failures = 0;
	return 1;
}
