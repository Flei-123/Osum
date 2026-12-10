#include "wifi.h"

#define PS_POLL_AID_FLAGS 0xc000

static struct sk_buff *frame_alloc(struct ieee80211_hw *hw, unsigned int length)
{
	struct sk_buff *skb = alloc_skb(hw->extra_tx_headroom + length, GFP_KERNEL);

	if (skb)
		skb_reserve(skb, hw->extra_tx_headroom);
	return skb;
}

struct sk_buff *ieee80211_probereq_get(struct ieee80211_hw *hw, const u8 *src_addr, const u8 *ssid, size_t ssid_len,
				       size_t tailroom)
{
	struct ieee80211_hdr_3addr *hdr;
	struct sk_buff *skb = frame_alloc(hw, sizeof(*hdr) + 2 + ssid_len + tailroom);
	u8 *ie;

	if (!skb)
		return NULL;
	hdr = skb_put_zero(skb, sizeof(*hdr));
	hdr->frame_control = cpu_to_le16(IEEE80211_FTYPE_MGMT | IEEE80211_STYPE_PROBE_REQ);
	eth_broadcast_addr(hdr->addr1);
	memcpy(hdr->addr2, src_addr, ETH_ALEN);
	eth_broadcast_addr(hdr->addr3);
	ie = skb_put(skb, 2 + ssid_len);
	ie[0] = WLAN_EID_SSID;
	ie[1] = ssid_len;
	if (ssid_len)
		memcpy(ie + 2, ssid, ssid_len);
	return skb;
}

struct sk_buff *ieee80211_nullfunc_get(struct ieee80211_hw *hw, struct ieee80211_vif *vif, int link_id, bool qos_ok)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of_vif(vif);
	struct ieee80211_qos_hdr *hdr;
	unsigned int length = qos_ok ? sizeof(*hdr) : sizeof(struct ieee80211_hdr_3addr);
	struct sk_buff *skb = frame_alloc(hw, length);
	u16 type = IEEE80211_FTYPE_DATA | IEEE80211_FCTL_TODS;

	(void)link_id;
	if (!skb)
		return NULL;
	hdr = skb_put_zero(skb, length);
	hdr->frame_control = cpu_to_le16(type | (qos_ok ? IEEE80211_STYPE_QOS_NULLFUNC : IEEE80211_STYPE_NULLFUNC));
	memcpy(hdr->addr1, w->bssid, ETH_ALEN);
	memcpy(hdr->addr2, vif->addr, ETH_ALEN);
	memcpy(hdr->addr3, w->bssid, ETH_ALEN);
	return skb;
}

struct sk_buff *ieee80211_pspoll_get(struct ieee80211_hw *hw, struct ieee80211_vif *vif)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of_vif(vif);
	struct ieee80211_pspoll *poll;
	struct sk_buff *skb = frame_alloc(hw, sizeof(*poll));

	if (!skb)
		return NULL;
	poll = skb_put_zero(skb, sizeof(*poll));
	poll->frame_control = cpu_to_le16(IEEE80211_FTYPE_CTL | IEEE80211_STYPE_PSPOLL | IEEE80211_FCTL_PM);
	poll->aid = cpu_to_le16(vif->cfg.aid | PS_POLL_AID_FLAGS);
	memcpy(poll->bssid, w->bssid, ETH_ALEN);
	memcpy(poll->ta, vif->addr, ETH_ALEN);
	return skb;
}

struct sk_buff *ieee80211_beacon_get_tim(struct ieee80211_hw *hw, struct ieee80211_vif *vif, u16 *tim_offset,
					 u16 *tim_length, unsigned int link_id)
{
	(void)hw;
	(void)vif;
	(void)tim_offset;
	(void)tim_length;
	(void)link_id;
	return NULL;
}
