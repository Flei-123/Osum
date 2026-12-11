#include "wifi.h"
#include <linux/ieee80211.h>

static size_t rx_hdrlen(__le16 fc)
{
	size_t hdrlen = 24;

	if (ieee80211_is_data(fc)) {
		if (ieee80211_has_a4(fc))
			hdrlen = 30;
		if (ieee80211_is_data_qos(fc)) {
			hdrlen += IEEE80211_QOS_CTL_LEN;
			if (ieee80211_has_order(fc))
				hdrlen += IEEE80211_HT_CTL_LEN;
		}
		return hdrlen;
	}
	if (ieee80211_is_mgmt(fc) && ieee80211_has_order(fc))
		return hdrlen + IEEE80211_HT_CTL_LEN;
	return hdrlen;
}

long long lkpi80211_rx_copy(struct sk_buff *skb, void *dst, size_t room, bool *decrypted)
{
	const struct ieee80211_rx_status *status = IEEE80211_SKB_RXCB(skb);
	const u8 *src = skb->data;
	size_t len = skb->len;
	u8 *out = dst;
	bool dec = (status->flag & RX_FLAG_DECRYPTED) != 0;

	if (decrypted)
		*decrypted = dec;
	if (dec && len >= 2) {
		__le16 fc;

		memcpy(&fc, src, sizeof(fc));
		if (ieee80211_has_protected(fc)) {
			size_t hdr = rx_hdrlen(fc);
			size_t iv = (status->flag & RX_FLAG_IV_STRIPPED) ? 0 : IEEE80211_CCMP_HDR_LEN;
			size_t mic = (status->flag & RX_FLAG_MIC_STRIPPED) ? 0 : IEEE80211_CCMP_MIC_LEN;
			size_t body;

			if (len < hdr + iv + mic)
				return -1;
			body = len - hdr - iv - mic;
			if (hdr + body > room)
				return -1;
			memcpy(out, src, hdr);
			/* Clear Protected bit after stripping HW-decrypted CCMP framing. */
			out[1] &= ~(u8)(IEEE80211_FCTL_PROTECTED >> 8);
			if (body)
				memcpy(out + hdr, src + hdr + iv, body);
			return (long long)(hdr + body);
		}
	}
	if (len > room)
		return -1;
	memcpy(out, src, len);
	return (long long)len;
}

static struct lkpi_wifi_hw *owner(struct ieee80211_vif *vif)
{
	return (struct lkpi_wifi_hw *)((u8 *)vif - __builtin_offsetof(struct lkpi_wifi_hw, vif));
}

static bool status_failed_crc(struct sk_buff *skb)
{
	return (IEEE80211_SKB_RXCB(skb)->flag & (RX_FLAG_FAILED_FCS_CRC | RX_FLAG_FAILED_PLCP_CRC)) != 0;
}

/* False when the frame is too short to hold an FCS and must be dropped. */
static bool strip_fcs(struct ieee80211_hw *hw, struct sk_buff *skb)
{
	if (!ieee80211_hw_check(hw, RX_INCLUDES_FCS))
		return true;
	if (skb->len < LKPI_WIFI_FCS_LEN)
		return false;
	skb_trim(skb, skb->len - LKPI_WIFI_FCS_LEN);
	return true;
}

void ieee80211_rx_napi(struct ieee80211_hw *hw, struct ieee80211_sta *sta, struct sk_buff *skb, struct napi_struct *napi)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);

	(void)sta;
	(void)napi;
	lkpi_diag.rx_up++;
	if (!w->upcalls.rx || !w->state.started) {
		kfree_skb(skb);
		return;
	}
	/* mac80211 drops frames with a failed checksum and strips the trailing FCS of drivers that set
	 * RX_INCLUDES_FCS (rtw89 does). The OS wlan stack walks the information elements up to the end of the
	 * frame, so four stray FCS bytes make it reject every beacon as truncated. */
	if (status_failed_crc(skb) || !strip_fcs(hw, skb)) {
		kfree_skb(skb);
		return;
	}
	w->upcalls.rx(w->upcall_ctx, skb);
}

void ieee80211_tx_status_skb(struct ieee80211_hw *hw, struct sk_buff *skb)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);

	if (!w->upcalls.tx_status) {
		kfree_skb(skb);
		return;
	}
	/* Like mac80211, a failed transmission is reported by leaving IEEE80211_TX_STAT_ACK unset: rtw89 calls this
	 * function for every completed frame, acked or not (pci.c rtw89_pci_tx_status). */
	w->upcalls.tx_status(w->upcall_ctx, skb, (IEEE80211_SKB_CB(skb)->flags & IEEE80211_TX_STAT_ACK) != 0);
}

void ieee80211_free_txskb(struct ieee80211_hw *hw, struct sk_buff *skb)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);

	if (w->upcalls.tx_status)
		w->upcalls.tx_status(w->upcall_ctx, skb, false);
	else
		kfree_skb(skb);
}

void ieee80211_scan_completed(struct ieee80211_hw *hw, struct cfg80211_scan_info *info)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);

	if (!w->state.scanning)
		return;
	w->state.scanning = 0;
	if (w->upcalls.scan_done)
		w->upcalls.scan_done(w->upcall_ctx, info->aborted);
}

void ieee80211_beacon_loss(struct ieee80211_vif *vif)
{
	struct lkpi_wifi_hw *w = owner(vif);

	if (w->upcalls.beacon_loss && w->state.sta_state >= IEEE80211_STA_ASSOC)
		w->upcalls.beacon_loss(w->upcall_ctx);
}

void ieee80211_connection_loss(struct ieee80211_vif *vif)
{
	struct lkpi_wifi_hw *w = owner(vif);

	if (w->upcalls.connection_loss && w->state.sta_state >= IEEE80211_STA_AUTH)
		w->upcalls.connection_loss(w->upcall_ctx);
}

void ieee80211_restart_hw(struct ieee80211_hw *hw)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);

	_printk("lkpi: restart requested by the driver\n");
	lkpi_wifi_restart_request(w);
	if (w->upcalls.restart)
		w->upcalls.restart(w->upcall_ctx);
}
