// SPDX-License-Identifier: GPL-2.0-only
/* Read-only dump of the rtw89 state that decides whether a scan can hear anything: scan bookkeeping, firmware
 * command counters, PCI interrupt masks and the RX/FWCMD ring indexes. Built against the pinned driver tree
 * (rtwmod.sh), called from lkpi_diag_report(); it never writes a register. */
#include "core.h"
#include "pci.h"
#include "reg.h"
#include "rtw_diag.h"

void lkpi_diag_set_driver_hook(void (*hook)(struct ieee80211_hw *hw));

static u32 ring_hw_index(struct rtw89_dev *rtwdev, const struct rtw89_pci_dma_ring *ring)
{
	return rtw89_read32(rtwdev, ring->addr.idx);
}

static void dump_core(struct rtw89_dev *rtwdev)
{
	const struct rtw89_hw_scan_info *scan = &rtwdev->scan_info;

	_printk("lkpi: diag rtw89 flags=0x%lx scanning=%d abort=%d last_chan=%u vif=%d h2c_seq=%u h2c_cnt=%u c2h_cnt=%u rx_fltr=0x%x\n",
		rtwdev->flags[0], (int)rtwdev->scanning, (int)scan->abort, scan->last_chan_idx, scan->scanning_vif ? 1 : 0,
		(unsigned int)rtwdev->fw.h2c_seq, (unsigned int)rtwdev->fw.h2c_counter, (unsigned int)rtwdev->fw.c2h_counter,
		rtwdev->hal.rx_fltr);
}

static void dump_irq(struct rtw89_dev *rtwdev, struct rtw89_pci *rtwpci)
{
	_printk("lkpi: diag rtw89 pci running=%d lowpower=%d recovery=%d napi=0x%lx himr0=0x%x hisr0=0x%x pcie_himr=0x%x pcie_hisr=0x%x hisr10=0x%x\n",
		(int)rtwpci->running, (int)rtwpci->low_power, (int)rtwpci->under_recovery, rtwdev->napi.state,
		rtw89_read32(rtwdev, R_AX_HIMR0), rtw89_read32(rtwdev, R_AX_HISR0), rtw89_read32(rtwdev, R_AX_PCIE_HIMR00),
		rtw89_read32(rtwdev, R_AX_PCIE_HISR00), rtw89_read32(rtwdev, R_AX_PCIE_HISR10));
}

static void dump_rings(struct rtw89_dev *rtwdev, struct rtw89_pci *rtwpci)
{
	const struct rtw89_pci_dma_ring *rxq = &rtwpci->rx_rings[RTW89_RXCH_RXQ].bd_ring;
	const struct rtw89_pci_dma_ring *rpq = &rtwpci->rx_rings[RTW89_RXCH_RPQ].bd_ring;
	const struct rtw89_pci_dma_ring *fwcmd = &rtwpci->tx_rings[RTW89_TXCH_CH12].bd_ring;

	_printk("lkpi: diag rtw89 rxq len=%u wp=%u rp=%u hw=0x%x rpq len=%u wp=%u rp=%u hw=0x%x fwcmd len=%u wp=%u rp=%u hw=0x%x\n",
		rxq->len, rxq->wp, rxq->rp, ring_hw_index(rtwdev, rxq), rpq->len, rpq->wp, rpq->rp,
		ring_hw_index(rtwdev, rpq), fwcmd->len, fwcmd->wp, fwcmd->rp, ring_hw_index(rtwdev, fwcmd));
}

static void rtw_diag_dump(struct ieee80211_hw *hw)
{
	struct rtw89_dev *rtwdev = hw->priv;
	struct rtw89_pci *rtwpci = (struct rtw89_pci *)rtwdev->priv;

	dump_core(rtwdev);
	dump_irq(rtwdev, rtwpci);
	dump_rings(rtwdev, rtwpci);
}

void rtw_diag_install(void)
{
	lkpi_diag_set_driver_hook(rtw_diag_dump);
}
