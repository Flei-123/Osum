/* Probe, compiled against the pinned rtw89 tree and never linked: tools/lkpi80211/rtw89.sh reads the
 * symbol sizes with `nm -S` and hands them to the shim host test (wifi_rtw_sizes_harness.c).
 * Every array uses the driver's own expression, so a bumped tree pin changes the numbers by itself. */
#include "core.h"
#include "pci.h"

/* ieee80211_alloc_hw(): rtw89_alloc_ieee80211_hw() adds the bus data to the device struct. */
char rtw_priv_bytes[sizeof(struct rtw89_dev) + sizeof(struct rtw89_pci)];
/* struct_size_t() of the shim is overflow-checked and no constant expression; same value. */
#define FLEX_SIZE(type, member, count) (sizeof(type) + (count) * sizeof(((type *)0)->member[0]))
/* rtw89_core_register_hw() with support_mlo == false, i.e. one link. */
char rtw_vif_bytes[FLEX_SIZE(struct rtw89_vif, links_inst, 1)];
char rtw_sta_bytes[FLEX_SIZE(struct rtw89_sta, links_inst, 1)];
char rtw_txq_bytes[sizeof(struct rtw89_txq)];
char rtw_chanctx_bytes[sizeof(struct rtw89_chanctx_cfg)];
/* rtw89_pci_alloc_rx_ring(): every ring entry is a dev_alloc_skb(RTW89_PCI_RX_BUF_SIZE) held until unbind. */
char rtw_rx_buf_bytes[RTW89_PCI_RX_BUF_SIZE];
char rtw_rx_skbs[RTW89_PCI_RXBD_NUM_MAX * RTW89_RXCH_NUM];
