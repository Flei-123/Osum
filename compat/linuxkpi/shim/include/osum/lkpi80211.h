#ifndef OSUM_LKPI80211_H
#define OSUM_LKPI80211_H

#include <net/mac80211.h>

#define LKPI80211_ENOSYS (-38)
#define LKPI80211_EINVAL (-22)
#define LKPI80211_EPROTO (-71)

struct lkpi80211_upcalls {
	void (*rx)(void *ctx, struct sk_buff *skb);
	void (*tx_status)(void *ctx, struct sk_buff *skb, bool acked);
	void (*scan_done)(void *ctx, bool aborted);
	void (*beacon_loss)(void *ctx);
	void (*connection_loss)(void *ctx);
	void (*restart)(void *ctx);
};

struct lkpi80211_state {
	u32 sta_state;
	u32 keys;
	u8 started;
	u8 iface;
	u8 chanctx;
	u8 assigned;
	u8 scanning;
	u8 registered;
};

void lkpi80211_set_upcalls(struct ieee80211_hw *hw, const struct lkpi80211_upcalls *upcalls, void *ctx);
int lkpi80211_stage_key(struct ieee80211_hw *hw, bool pairwise, u8 keyidx, const u8 *key, u8 len);
long long lkpi80211_rx_copy(struct sk_buff *skb, void *dst, size_t room, bool *decrypted);
int lkpi80211_apply(struct ieee80211_hw *hw, const u64 *ops, u32 count);
int lkpi80211_op(struct ieee80211_hw *hw, u32 op, u64 arg);
/* Driver-specific step mac80211 would take before a scan; op_hw_scan runs it on the filled request (the hook may adjust it)
 * while no channel context is assigned. */
void lkpi_wifi_set_scan_prepare_hook(void (*hook)(struct ieee80211_hw *hw, struct ieee80211_scan_request *req));
int lkpi80211_tx(struct ieee80211_hw *hw, struct sk_buff *skb);
/* The AP being joined. Frames it sends (beacon, probe response, association response) are recorded through
 * lkpi80211_note_ap_frame and handed to the driver as the station's HT/VHT capabilities when it enters ASSOC. */
void lkpi80211_set_bssid(struct ieee80211_hw *hw, const u8 *bssid);
void lkpi80211_note_ap_frame(struct ieee80211_hw *hw, const u8 *frame, size_t len);
int lkpi80211_restart_service(struct ieee80211_hw *hw);
void lkpi80211_state_get(const struct ieee80211_hw *hw, struct lkpi80211_state *out);
int lkpi_wifi_glue_attach(struct ieee80211_hw *hw, void (*poll)(struct ieee80211_hw *hw));
int lkpi_wifi_glue_attach_when_ready(unsigned int rounds);
struct ieee80211_hw *lkpi_wifi_registered_hw(void);
void lkpi_wifi_glue_detach(void);
u32 lkpi_skb_free_count(void);
u32 lkpi_skb_pool_size(void);
u32 lkpi_skb_error_count(void);

#endif
