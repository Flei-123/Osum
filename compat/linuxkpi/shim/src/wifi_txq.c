#include "wifi.h"

#define TXQ_COUNT (IEEE80211_NUM_TIDS + 1)
#define MGMT_TID IEEE80211_NUM_TIDS
#define QOS_TID_MASK 7
/* The sequence number starts at bit 4 of seq_ctrl; the low four bits are the fragment number. */
#define SEQ_CTRL_STEP 0x10

static const u8 ac_of_tid[QOS_TID_MASK + 1] = {
	IEEE80211_AC_BE, IEEE80211_AC_BK, IEEE80211_AC_BK, IEEE80211_AC_BE,
	IEEE80211_AC_VI, IEEE80211_AC_VI, IEEE80211_AC_VO, IEEE80211_AC_VO,
};

void lkpi_txq_release(struct lkpi_wifi_hw *w)
{
	int i;

	for (i = 0; i < TXQ_COUNT; i++) {
		skb_queue_purge(&w->txq_queue[i]);
		kfree(w->sta.sta.txq[i]);
		w->sta.sta.txq[i] = NULL;
	}
}

void lkpi_txq_reset(struct lkpi_wifi_hw *w)
{
	int i;

	for (i = 0; i < TXQ_COUNT; i++) {
		skb_queue_purge(&w->txq_queue[i]);
		if (w->sta.sta.txq[i])
			memset(w->sta.sta.txq[i]->drv_priv, 0, w->hw.txq_data_size);
	}
}

int lkpi_txq_attach(struct lkpi_wifi_hw *w)
{
	size_t size = sizeof(struct ieee80211_txq) + w->hw.txq_data_size;
	int i;

	for (i = 0; i < TXQ_COUNT; i++) {
		struct ieee80211_txq *txq = kzalloc(size, GFP_KERNEL);

		if (!txq) {
			lkpi_txq_release(w);
			return LKPI80211_EINVAL;
		}
		txq->vif = &w->vif.vif;
		txq->sta = &w->sta.sta;
		txq->tid = i;
		txq->ac = i == MGMT_TID ? IEEE80211_AC_VO : ac_of_tid[i & QOS_TID_MASK];
		skb_queue_head_init(&w->txq_queue[i]);
		w->sta.sta.txq[i] = txq;
	}
	return 0;
}

static int txq_index_of(struct lkpi_wifi_hw *w, struct sk_buff *skb)
{
	struct ieee80211_hdr *hdr = (struct ieee80211_hdr *)skb->data;

	/* Like mac80211: management frames use the TXQ only for drivers that opt in (iwlmvm).
	 * rtw89 does not; it kicks off the ring of qsel(txq->tid 16) = BE while the frame sits
	 * in the management ring (CH8), so auth/assoc would never leave the card. */
	if (ieee80211_is_mgmt(hdr->frame_control))
		return ieee80211_hw_check(&w->hw, STA_MMPDU_TXQ) ? MGMT_TID : -1;
	if (ieee80211_is_data_qos(hdr->frame_control))
		return *ieee80211_get_qos_ctl(hdr) & QOS_TID_MASK;
	if (ieee80211_is_data(hdr->frame_control))
		return 0;
	return -1;
}

/* mac80211 numbers every frame that is not QoS data from one counter per interface (ieee80211_tx_h_sequence) and
 * flags it ASSIGN_SEQ for firmware that stamps numbers itself (iwlmvm). The OS stack builds its frames with sequence 0.
 * The 802.11 duplicate filter keys on that number: an AP drops a retry whose number equals the last frame it accepted
 * (and still acknowledges it), so with a constant 0 every frame the radio had to repeat is lost without a trace in
 * TCP. The OS stack sends no QoS data (mac80211 counts those per TID). */
void lkpi_tx_assign_seq(struct lkpi_wifi_hw *w, struct sk_buff *skb)
{
	struct ieee80211_hdr *hdr = (struct ieee80211_hdr *)skb->data;

	if (skb->len < sizeof(struct ieee80211_hdr_3addr) || ieee80211_is_ctl(hdr->frame_control) ||
	    ieee80211_is_data_qos(hdr->frame_control))
		return;
	IEEE80211_SKB_CB(skb)->flags |= IEEE80211_TX_CTL_ASSIGN_SEQ;
	hdr->seq_ctrl = cpu_to_le16(w->tx_seq);
	w->tx_seq += SEQ_CTRL_STEP;
}

bool lkpi_txq_enqueue(struct lkpi_wifi_hw *w, struct sk_buff *skb)
{
	int index;

	if (!w->ops->wake_tx_queue || !w->sta.sta.txq[0] || skb->len < sizeof(struct ieee80211_hdr_3addr))
		return false;
	index = txq_index_of(w, skb);
	if (index < 0)
		return false;
	__skb_queue_tail(&w->txq_queue[index], skb);
	lkpi_diag_note_txq_depth(skb_queue_len(&w->txq_queue[index]));
	w->ops->wake_tx_queue(&w->hw, w->sta.sta.txq[index]);
	return true;
}

struct sk_buff *ieee80211_tx_dequeue(struct ieee80211_hw *hw, struct ieee80211_txq *txq)
{
	return __skb_dequeue(&lkpi_wifi_of(hw)->txq_queue[txq->tid]);
}

void ieee80211_txq_schedule_start(struct ieee80211_hw *hw, u8 ac)
{
	lkpi_wifi_of(hw)->txq_cursor[ac] = 0;
}

struct ieee80211_txq *ieee80211_next_txq(struct ieee80211_hw *hw, u8 ac)
{
	struct lkpi_wifi_hw *w = lkpi_wifi_of(hw);
	u8 *cursor = &w->txq_cursor[ac];

	while (*cursor < TXQ_COUNT) {
		int index = (*cursor)++;

		if (w->sta.sta.txq[index] && w->sta.sta.txq[index]->ac == ac && w->txq_queue[index].first)
			return w->sta.sta.txq[index];
	}
	return NULL;
}

void __ieee80211_schedule_txq(struct ieee80211_hw *hw, struct ieee80211_txq *txq, bool force)
{
	(void)hw;
	(void)txq;
	(void)force;
}

void ieee80211_txq_get_depth(struct ieee80211_txq *txq, unsigned long *frame_cnt, unsigned long *byte_cnt)
{
	struct sk_buff_head *queue = &lkpi_wifi_of_sta(txq->sta)->txq_queue[txq->tid];
	struct sk_buff *skb;
	unsigned long frames = 0;
	unsigned long bytes = 0;

	for (skb = queue->first; skb; skb = skb->next) {
		frames++;
		bytes += skb->len;
	}
	if (frame_cnt)
		*frame_cnt = frames;
	if (byte_cnt)
		*byte_cnt = bytes;
}
