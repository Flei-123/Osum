// SPDX-License-Identifier: GPL-2.0-only
/* Read-only dump of the rtw89 state that decides whether a scan can hear anything: scan bookkeeping, firmware
 * command counters, PCI interrupt masks, the RX/FWCMD ring indexes, the channel the radio sits on and the driver's
 * cached false-alarm counters. Built against the pinned driver tree (rtwmod.sh), called from lkpi_diag_report(); it never
 * writes a register. Lines stay under the 88 characters the kernel log keeps per entry. */
#include "core.h"
#include "pci.h"
#include "reg.h"
#include "rtw_diag.h"

void lkpi_diag_set_driver_hook(void (*hook)(struct ieee80211_hw *hw, unsigned int report));

static u32 ring_hw_index(struct rtw89_dev *rtwdev, const struct rtw89_pci_dma_ring *ring)
{
	return FIELD_GET(TXBD_HW_IDX_MASK, rtw89_read32(rtwdev, ring->addr.idx));
}

static void dump_core(struct rtw89_dev *rtwdev, unsigned int n)
{
	const struct rtw89_hw_scan_info *scan = &rtwdev->scan_info;

	_printk("lkpi: diag #%u rtw fl=0x%lx sc=%d ab=%d last=%u vif=%d h2c=%u c2h=%u\n", n, rtwdev->flags[0],
		(int)rtwdev->scanning, (int)scan->abort, scan->last_chan_idx, scan->scanning_vif ? 1 : 0,
		(unsigned int)rtwdev->fw.h2c_counter, (unsigned int)rtwdev->fw.c2h_counter);
}

static void dump_irq(struct rtw89_dev *rtwdev, struct rtw89_pci *rtwpci, unsigned int n)
{
	_printk("lkpi: diag #%u pci run=%d lp=%d rec=%d napi=0x%lx fltr=0x%x\n", n, (int)rtwpci->running,
		(int)rtwpci->low_power, (int)rtwpci->under_recovery, rtwdev->napi.state, rtwdev->hal.rx_fltr);
	_printk("lkpi: diag #%u irq him0=0x%x his0=0x%x h10=0x%x\n", n, rtw89_read32(rtwdev, R_AX_HIMR0),
		rtw89_read32(rtwdev, R_AX_HISR0), rtw89_read32(rtwdev, R_AX_PCIE_HISR10));
	_printk("lkpi: diag #%u pcie him=0x%x his=0x%x\n", n, rtw89_read32(rtwdev, R_AX_PCIE_HIMR00),
		rtw89_read32(rtwdev, R_AX_PCIE_HISR00));
}

static void dump_rings(struct rtw89_dev *rtwdev, struct rtw89_pci *rtwpci, unsigned int n)
{
	const struct rtw89_pci_dma_ring *rxq = &rtwpci->rx_rings[RTW89_RXCH_RXQ].bd_ring;
	const struct rtw89_pci_dma_ring *rpq = &rtwpci->rx_rings[RTW89_RXCH_RPQ].bd_ring;
	const struct rtw89_pci_dma_ring *cmd = &rtwpci->tx_rings[RTW89_TXCH_CH12].bd_ring;

	_printk("lkpi: diag #%u ring wp/rp/hw rxq=%u/%u/%u rpq=%u/%u/%u cmd=%u/%u/%u\n", n, rxq->wp, rxq->rp,
		ring_hw_index(rtwdev, rxq), rpq->wp, rpq->rp, ring_hw_index(rtwdev, rpq), cmd->wp, cmd->rp,
		ring_hw_index(rtwdev, cmd));
}

/* The driver's cached channel-load results: rtw89_track_work refreshes them every 2 s and skips that while a scan runs,
 * so zeros during a scan say nothing about the receiver (the frame census in wifi_diag.c does). */
static void dump_radio(struct rtw89_dev *rtwdev, unsigned int n)
{
	const struct rtw89_chan *chan = rtw89_chan_get(rtwdev, RTW89_CHANCTX_0);
	const struct rtw89_env_monitor_info *env = &rtwdev->env_monitor;

	_printk("lkpi: diag #%u chan=%u pri=%u band=%d bw=%d fa cck=%u ofdm=%u tot=%u\n", n, chan->channel,
		chan->primary_channel, (int)chan->band_type, (int)chan->band_width, env->ifs_clm_cckfa,
		env->ifs_clm_ofdmfa, env->ifs_clm_total_ifs);
}

static void rtw_diag_dump(struct ieee80211_hw *hw, unsigned int n)
{
	struct rtw89_dev *rtwdev = hw->priv;
	struct rtw89_pci *rtwpci = (struct rtw89_pci *)rtwdev->priv;

	dump_core(rtwdev, n);
	dump_irq(rtwdev, rtwpci, n);
	dump_rings(rtwdev, rtwpci, n);
	dump_radio(rtwdev, n);
}

void rtw_diag_install(void)
{
	lkpi_diag_set_driver_hook(rtw_diag_dump);
}
