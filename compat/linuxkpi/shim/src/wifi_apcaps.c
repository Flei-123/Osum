#include "wifi.h"
#include <linux/ieee80211.h>

/* What the access point told us about itself, taken from the frames it sent (beacon, probe response, association
 * response). mac80211 puts this into sta->deflink before the station reaches ASSOC; the iwlmvm rate firmware (TLC) picks
 * HT/VHT rates only from there and treats a station without it as an 802.11a/g peer. HE is not passed on: it needs BSS
 * state the OS stack does not deliver yet (HE operation, BSS colour, MU EDCA), and firmware that is told "HE" without it
 * rejects the context command. */

#define RATE_VALUE_MASK 0x7f
/* IE rates count 500 kbit/s, ieee80211_rate.bitrate 100 kbit/s. */
#define RATE_IE_TO_BITRATE 5
#define VHT_NSS_MAX 8
#define VHT_MCS_BITS 2
#define HT_NSS_MAX 4

static bool same_addr(const u8 *a, const u8 *b)
{
	return !memcmp(a, b, ETH_ALEN);
}

static bool is_zero_addr(const u8 *a)
{
	static const u8 zero[ETH_ALEN];

	return same_addr(a, zero);
}

/* Offset of the information elements in the management frames that carry the AP's capabilities, 0 for all others. */
static size_t ies_offset(const struct ieee80211_mgmt *mgmt, size_t len)
{
	size_t at = 0;

	if (ieee80211_is_beacon(mgmt->frame_control))
		at = offsetof(struct ieee80211_mgmt, u.beacon.variable);
	else if (ieee80211_is_probe_resp(mgmt->frame_control))
		at = offsetof(struct ieee80211_mgmt, u.probe_resp.variable);
	else if (ieee80211_is_assoc_resp(mgmt->frame_control) || ieee80211_is_reassoc_resp(mgmt->frame_control))
		at = offsetof(struct ieee80211_mgmt, u.assoc_resp.variable);
	return at <= len ? at : 0;
}

static void add_rates(struct lkpi_ap_caps *caps, const u8 *data, u8 len)
{
	while (len-- && caps->n_rates < LKPI_AP_RATES_MAX)
		caps->rates[caps->n_rates++] = *data++ & RATE_VALUE_MASK;
}

static void take_ie(struct lkpi_ap_caps *caps, u8 id, const u8 *data, u8 len)
{
	switch (id) {
	case WLAN_EID_SUPP_RATES:
	case WLAN_EID_EXT_SUPP_RATES:
		add_rates(caps, data, len);
		break;
	case WLAN_EID_HT_CAPABILITY:
		if (len == sizeof(caps->ht)) {
			memcpy(&caps->ht, data, len);
			caps->has_ht = true;
		}
		break;
	case WLAN_EID_VHT_CAPABILITY:
		if (len == sizeof(caps->vht)) {
			memcpy(&caps->vht, data, len);
			caps->has_vht = true;
		}
		break;
	}
}

static void parse_ies(struct lkpi_ap_caps *caps, const u8 *ies, size_t len)
{
	while (len >= 2 && (size_t)ies[1] + 2 <= len) {
		take_ie(caps, ies[0], ies + 2, ies[1]);
		len -= (size_t)ies[1] + 2;
		ies += (size_t)ies[1] + 2;
	}
}

void lkpi80211_note_ap_frame(struct ieee80211_hw *hw, const u8 *frame, size_t len)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);
	const struct ieee80211_mgmt *mgmt = (const struct ieee80211_mgmt *)frame;
	struct lkpi_ap_caps caps = { 0 };
	size_t at;

	if (len < sizeof(struct ieee80211_hdr_3addr) || !ieee80211_is_mgmt(mgmt->frame_control) || is_zero_addr(w->bssid) ||
	    !same_addr(mgmt->bssid, w->bssid))
		return;
	at = ies_offset(mgmt, len);
	if (!at)
		return;
	parse_ies(&caps, frame + at, len - at);
	/* A frame without any rate is not a usable record of the AP. */
	if (!caps.n_rates)
		return;
	memcpy(caps.bssid, w->bssid, ETH_ALEN);
	caps.valid = true;
	w->ap_caps = caps;
}

/* Rates the AP supports that the radio has too, as a bit mask over sband->bitrates (like ieee80211_parse_bitrates). */
static u32 common_rates(const struct ieee80211_supported_band *sband, const struct lkpi_ap_caps *caps)
{
	u32 rates = 0;
	int i, r;

	for (i = 0; i < sband->n_bitrates; i++)
		for (r = 0; r < caps->n_rates; r++)
			if (sband->bitrates[i].bitrate == caps->rates[r] * RATE_IE_TO_BITRATE)
				rates |= BIT(i);
	return rates;
}

static u8 ht_streams(const struct ieee80211_sta_ht_cap *ht)
{
	u8 nss = 0;
	int i;

	for (i = 0; i < HT_NSS_MAX; i++)
		if (ht->mcs.rx_mask[i])
			nss = i + 1;
	return nss;
}

static u8 vht_streams(const struct ieee80211_sta_vht_cap *vht)
{
	u16 map = le16_to_cpu(vht->vht_mcs.rx_mcs_map);
	u8 nss = 0;
	int i;

	/* An all-zero map reads as "MCS 0-7 on every stream", so a peer without VHT must not be counted. */
	if (!vht->vht_supported)
		return 0;
	for (i = 0; i < VHT_NSS_MAX; i++)
		if (((map >> (i * VHT_MCS_BITS)) & ((1 << VHT_MCS_BITS) - 1)) != IEEE80211_VHT_MCS_NOT_SUPPORTED)
			nss = i + 1;
	return nss;
}

static enum ieee80211_smps_mode smps_of(u16 ht_cap)
{
	switch ((ht_cap & IEEE80211_HT_CAP_SM_PS) >> IEEE80211_HT_CAP_SM_PS_SHIFT) {
	case WLAN_HT_CAP_SM_PS_STATIC:
		return IEEE80211_SMPS_STATIC;
	case WLAN_HT_CAP_SM_PS_DYNAMIC:
		return IEEE80211_SMPS_DYNAMIC;
	}
	return IEEE80211_SMPS_OFF;
}

/* Like ieee80211_ht_cap_ie_to_sta_ht_cap: the peer's values, limited to the MCS the radio can send. */
static void fill_ht(struct ieee80211_link_sta *link, const struct ieee80211_sta_ht_cap *own, const struct ieee80211_ht_cap *ie)
{
	struct ieee80211_sta_ht_cap *ht = &link->ht_cap;
	int i;

	ht->ht_supported = true;
	ht->cap = le16_to_cpu(ie->cap_info);
	ht->ampdu_factor = ie->ampdu_params_info & IEEE80211_HT_AMPDU_PARM_FACTOR;
	ht->ampdu_density = (ie->ampdu_params_info & IEEE80211_HT_AMPDU_PARM_DENSITY) >> IEEE80211_HT_AMPDU_PARM_DENSITY_SHIFT;
	ht->mcs = ie->mcs;
	for (i = 0; i < IEEE80211_HT_MCS_MASK_LEN; i++)
		ht->mcs.rx_mask[i] &= own->mcs.rx_mask[i];
	link->smps_mode = smps_of(ht->cap);
}

static void fill_vht(struct ieee80211_link_sta *link, const struct ieee80211_vht_cap *ie)
{
	link->vht_cap.vht_supported = true;
	link->vht_cap.cap = le32_to_cpu(ie->vht_cap_info);
	link->vht_cap.vht_mcs = ie->supp_mcs;
}

/* Called right before the station enters ASSOC, the point where mac80211 has parsed the association response. */
void lkpi_apcaps_apply(struct lkpi_wifi_hw *w)
{
	const struct lkpi_ap_caps *caps = &w->ap_caps;
	const struct ieee80211_supported_band *sband = w->wiphy->bands[w->join_band];
	struct ieee80211_link_sta *link = &w->sta.sta.deflink;
	u32 rates;
	u8 nss;

	if (!sband || !caps->valid || !same_addr(caps->bssid, w->bssid)) {
		_printk("lkpi: no AP capabilities seen, legacy peer\n");
		return;
	}
	rates = common_rates(sband, caps);
	if (rates)
		link->supp_rates[w->join_band] = rates;
	if (caps->has_ht && sband->ht_cap.ht_supported)
		fill_ht(link, &sband->ht_cap, &caps->ht);
	if (caps->has_vht && sband->vht_cap.vht_supported)
		fill_vht(link, &caps->vht);
	nss = max_t(u8, ht_streams(&link->ht_cap), vht_streams(&link->vht_cap));
	if (nss)
		link->rx_nss = nss;
	/* The shim joins on a 20 MHz channel context (fill_chanctx); the rate firmware must not plan wider PHY rates. */
	link->bandwidth = IEEE80211_STA_RX_BW_20;
	_printk("lkpi: AP caps ht %d vht %d nss %u rates 0x%x ch %u\n", link->ht_cap.ht_supported, link->vht_cap.vht_supported,
		(unsigned int)link->rx_nss, (unsigned int)link->supp_rates[w->join_band], (unsigned int)w->join_channel);
}
