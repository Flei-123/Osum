#ifndef LKPI_WIFI_H
#define LKPI_WIFI_H

#include <linux/kernel.h>
#include <osum/lkpi80211.h>
#include <osum/macplan_ops.h>

void lkpi_mmio_note_mapping(u64 virt);
void *lkpi_alloc_aligned(size_t size, size_t align);
struct page;
struct page *lkpi_virt_to_page(const void *addr);
size_t lkpi_heap_used(void);
bool lkpi_driver_released(void);

/* Upper bound for the driver private area. rtw89 asks for sizeof(rtw89_dev) + sizeof(rtw89_pci) = 474488
 * bytes (pinned 6.12.101); the area is a separate block so iwlwifi does not pay for it. */
#define LKPI_WIFI_PRIV_MAX (1024 * 1024)
#define LKPI_WIFI_OBJ_PRIV_MAX 6144

/* 2.4 GHz (14) + 5 GHz (up to 37 in the iwlwifi NVM channel map) fit with room to spare. */
#define LKPI_SCAN_CHANNELS 64
#define LKPI_KEY_DATA_MAX 32

union lkpi_wifi_key {
	struct ieee80211_key_conf conf;
	u8 raw[sizeof(struct ieee80211_key_conf) + LKPI_KEY_DATA_MAX];
};

/* The most recent beacon / probe response / association response of the AP being joined (wifi_apcaps.c). */
#define LKPI_AP_RATES_MAX 32

struct lkpi_ap_caps {
	u8 bssid[ETH_ALEN];
	u8 rates[LKPI_AP_RATES_MAX];
	u8 n_rates;
	bool valid;
	bool has_ht;
	bool has_vht;
	struct ieee80211_ht_cap ht;
	struct ieee80211_vht_cap vht;
};

struct lkpi_key_stage {
	u8 key[LKPI_KEY_DATA_MAX];
	u8 len;
	s8 keyidx;
	u8 valid;
};

struct lkpi_wifi_hw {
	struct ieee80211_hw hw;
	const struct ieee80211_ops *ops;
	u8 bssid[ETH_ALEN];
	struct wiphy *wiphy;
	struct wireless_dev wdev;
	u8 hw_blocked;
	u8 join_channel;
	u8 join_band;
	struct lkpi80211_state state;
	struct lkpi80211_upcalls upcalls;
	void *upcall_ctx;
	u8 used;
	u8 restart_pending;
	u8 restart_failures;
	u8 plan_stale;
	void *priv;
	struct {
		struct ieee80211_vif vif;
		u8 priv[LKPI_WIFI_OBJ_PRIV_MAX];
	} vif __attribute__((aligned(16)));
	struct {
		struct ieee80211_sta sta;
		u8 priv[LKPI_WIFI_OBJ_PRIV_MAX];
	} sta __attribute__((aligned(16)));
	struct {
		struct ieee80211_chanctx_conf ctx;
		u8 priv[LKPI_WIFI_OBJ_PRIV_MAX];
	} chanctx __attribute__((aligned(16)));
	struct {
		struct ieee80211_scan_request request;
		struct ieee80211_channel *channels[LKPI_SCAN_CHANNELS];
	} scan;
	struct sk_buff_head txq_queue[IEEE80211_NUM_TIDS + 1];
	u8 txq_cursor[IEEE80211_NUM_ACS];
	/* Next sequence-control value for frames that are not QoS data (see lkpi_tx_assign_seq). */
	u16 tx_seq;
	struct lkpi_ap_caps ap_caps;
	union lkpi_wifi_key pairwise;
	union lkpi_wifi_key group;
	struct lkpi_key_stage staged_pairwise;
	struct lkpi_key_stage staged_group;
	struct netdev_hw_addr_list mc_list;
};

struct lkpi_wifi_hw *lkpi_wifi_of(const struct ieee80211_hw *hw);
struct lkpi_wifi_hw *lkpi_wifi_of_vif(const struct ieee80211_vif *vif);
struct lkpi_wifi_hw *lkpi_wifi_of_sta(const struct ieee80211_sta *sta);
int lkpi_wifi_op(struct lkpi_wifi_hw *w, u32 op, u64 arg);

/* Length of the 802.11 frame check sequence; the pinned headers only define it inside mac80211 itself. */
#define LKPI_WIFI_FCS_LEN 4

/* Counters for the polled IRQ / NAPI / RX plumbing; dumped by lkpi_diag_report() (wifi_diag.c). */
struct lkpi_diag {
	u32 irq_polls;
	u32 irq_handler;
	u32 irq_thread;
	u32 napi_runs;
	u32 napi_polls;
	u32 napi_work;
	u32 rx_up;
	u32 rx_queued;
	u32 rx_dropped;
	u32 rx_take;
	u32 rx_got;
	u32 rx_copy_fail;
	/* Census of the frames handed to the OS wlan stack, by 802.11 class (lkpi_diag_note_rx_frame). */
	u32 frm_beacon;
	u32 frm_probe_resp;
	u32 frm_mgmt_other;
	u32 frm_ctrl;
	u32 frm_data;
	u32 frm_short;
	u32 tx_sent;
	u32 tx_rc_fail;
	u32 tx_acked;
	u32 tx_nack;
	/* Completions of data frames: all, retried by the radio, never acked; same three for frames of LKPI_DIAG_BIG_FRAME bytes
	 * or more, and the deepest software TX queue seen (frames the driver had not taken yet). */
	u32 txd_all;
	u32 txd_retried;
	u32 txd_failed;
	u32 txd_big;
	u32 txd_big_retried;
	u32 txd_big_failed;
	u32 txq_depth_max;
	u32 scan_start;
	u32 scan_channels;
	u32 scan_done;
	u32 scan_aborted;
	int scan_rc;
};
extern struct lkpi_diag lkpi_diag;
void lkpi_diag_report(struct ieee80211_hw *hw, const char *event);
void lkpi_diag_note_rx_frame(const u8 *frame, size_t len, const struct ieee80211_rx_status *status);
void lkpi_diag_set_target(const u8 *bssid);
void lkpi_diag_note_tx_frame(const u8 *frame, size_t len, int rc);
void lkpi_diag_note_tx_status(const u8 *frame, size_t len, bool acked);
void lkpi_diag_note_tx_data(struct sk_buff *skb, bool acked);
void lkpi_diag_note_txq_depth(u32 depth);
void lkpi_diag_set_driver_hook(void (*hook)(struct ieee80211_hw *hw, unsigned int report));
int lkpi_txq_attach(struct lkpi_wifi_hw *w);
void lkpi_txq_release(struct lkpi_wifi_hw *w);
void lkpi_txq_reset(struct lkpi_wifi_hw *w);
void lkpi_wifi_restart_request(struct lkpi_wifi_hw *w);
bool lkpi_wifi_plan_stale_swallows(struct lkpi_wifi_hw *w, u32 op);
bool lkpi_txq_enqueue(struct lkpi_wifi_hw *w, struct sk_buff *skb);
void lkpi_tx_assign_seq(struct lkpi_wifi_hw *w, struct sk_buff *skb);
void lkpi_apcaps_apply(struct lkpi_wifi_hw *w);
void lkpi_timers_run(unsigned long now);
void lkpi_work_run(void);
void lkpi_work_hold(void);
void lkpi_work_release(void);
#define LKPI_NS_PER_JIFFY (NSEC_PER_SEC / HZ)
void lkpi_time_advance_ns(u64 ns, bool sleeping);
void lkpi_time_sleep_ns(u64 ns);
void lkpi_time_tick(void);
u64 lkpi_time_ns(void);
void lkpi_napi_run(void);
void lkpi_irq_poll(void);
bool lkpi_irq_poll_active(void);
int lkpi_firmware_register(const char *name, const void *data, size_t size);
void lkpi_firmware_clear(void);
int lkpi_firmware_load(const char *name, const unsigned char *hash, size_t cap);
void *lkpi_devres_alloc(struct device *dev, size_t size, void (*release)(void *payload));
void lkpi_devres_release(struct device *dev);

#endif
