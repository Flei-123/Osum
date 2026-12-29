/* Host test: the allocation sizes the pinned rtw89 driver asks of the wifi shim.
 * tools/lkpi80211/rtw89.sh measures them in the driver tree (rtw89_sizes.c) and passes them as -D defines.
 * Regression for "lkpi: failed to allocate hw" on the Lenovo RTL8852BE: ieee80211_alloc_hw() refused the
 * 474488 byte private area and the RX rings did not fit the skb pool. */
#include <osum/lkpi80211.h>
#include <linux/ieee80211.h>
#include "lkpi_common.h"
#include "wifi_wiphy_lock_stub.h"

#if !defined(RTW_PRIV_BYTES) || !defined(RTW_VIF_BYTES) || !defined(RTW_STA_BYTES) || !defined(RTW_TXQ_BYTES) || \
	!defined(RTW_CHANCTX_BYTES) || !defined(RTW_RX_BUF_BYTES) || !defined(RTW_RX_SKBS)
#error "the rtw89 sizes come from the driver tree: build through build_wifi_rtw_sizes"
#endif

#define SYS_WRITE 1
#define SYS_EXIT 60
#define PRIV_ALIGN 16
#define PRIV_PATTERN 0xA5
#define FRAME_SKB_BYTES 2048
/* Live skbs on top of the RX rings: H2C commands, firmware chunks and TX frames. */
#define FRAME_SKBS 64

size_t lkpi_heap_used(void);

static u32 checks, failures;

static long sys3(long nr, long a, long b, long c)
{
	long ret;

	__asm__ volatile("syscall" : "=a"(ret) : "0"(nr), "D"(a), "S"(b), "d"(c) : "rcx", "r11", "memory");
	return ret;
}

static void out(const char *s)
{
	u32 n = 0;

	while (s[n])
		n++;
	sys3(SYS_WRITE, 1, (long)s, n);
}

static void out_num(const char *label, u64 v)
{
	char buf[32];
	int i = 31;

	buf[i] = 0;
	if (!v)
		buf[--i] = '0';
	while (v) {
		buf[--i] = '0' + v % 10;
		v /= 10;
	}
	out(label);
	out(buf + i);
	out("\n");
}

static void check(int ok, const char *what)
{
	checks++;
	if (ok)
		return;
	failures++;
	out("FAIL ");
	out(what);
	out("\n");
}

static int f_start(struct ieee80211_hw *hw)
{
	return 0;
}

static void f_stop(struct ieee80211_hw *hw, bool suspend)
{
}

static int f_add_interface(struct ieee80211_hw *hw, struct ieee80211_vif *vif)
{
	return 0;
}

static void f_remove_interface(struct ieee80211_hw *hw, struct ieee80211_vif *vif)
{
}

static int f_sta_state(struct ieee80211_hw *hw, struct ieee80211_vif *vif, struct ieee80211_sta *sta,
		       enum ieee80211_sta_state old_state, enum ieee80211_sta_state new_state)
{
	return 0;
}

static void f_tx(struct ieee80211_hw *hw, struct ieee80211_tx_control *control, struct sk_buff *skb)
{
}

static const struct ieee80211_ops rtw_ops = {
	.tx = f_tx, .start = f_start, .stop = f_stop, .add_interface = f_add_interface,
	.remove_interface = f_remove_interface, .sta_state = f_sta_state,
};

static void priv_area(void)
{
	size_t heap_before = lkpi_heap_used();
	struct ieee80211_hw *hw = ieee80211_alloc_hw(RTW_PRIV_BYTES, &rtw_ops);
	u8 *priv;
	u32 i;

	check(hw != NULL, "alloc_hw accepts the rtw89 private area (rtw89_dev + rtw89_pci)");
	if (!hw)
		return;
	priv = hw->priv;
	check(((u64)priv & (PRIV_ALIGN - 1)) == 0, "private area is 16-byte aligned");
	check(priv[0] == 0 && priv[RTW_PRIV_BYTES - 1] == 0, "private area starts zeroed");
	for (i = 0; i < RTW_PRIV_BYTES; i++)
		priv[i] = PRIV_PATTERN;
	hw->vif_data_size = RTW_VIF_BYTES;
	hw->sta_data_size = RTW_STA_BYTES;
	hw->txq_data_size = RTW_TXQ_BYTES;
	hw->chanctx_data_size = RTW_CHANCTX_BYTES;
	check(ieee80211_register_hw(hw) == 0, "register_hw accepts the rtw89 vif, sta, txq and chanctx data sizes");
	ieee80211_unregister_hw(hw);
	ieee80211_free_hw(hw);
	check(lkpi_heap_used() == heap_before, "free_hw returns the private area");
}

static void rx_rings(void)
{
	static struct sk_buff *ring[RTW_RX_SKBS];
	static struct sk_buff *frames[FRAME_SKBS];
	u32 i, ring_got = 0, frames_got = 0;

	for (i = 0; i < RTW_RX_SKBS; i++) {
		ring[i] = dev_alloc_skb(RTW_RX_BUF_BYTES);
		ring_got += ring[i] != NULL;
	}
	check(ring_got == RTW_RX_SKBS, "every RX ring buffer of the driver is served");
	check(ring[0] && skb_put(ring[0], RTW_RX_BUF_BYTES) != NULL, "an RX buffer can be filled to its last byte");
	for (i = 0; i < FRAME_SKBS; i++) {
		frames[i] = alloc_skb(FRAME_SKB_BYTES, 0);
		frames_got += frames[i] != NULL;
	}
	check(frames_got == FRAME_SKBS, "H2C and TX frames still fit next to the full RX rings");
	for (i = 0; i < RTW_RX_SKBS; i++)
		kfree_skb(ring[i]);
	for (i = 0; i < FRAME_SKBS; i++)
		kfree_skb(frames[i]);
	check(lkpi_skb_free_count() == lkpi_skb_pool_size(), "every skb returned");
}

int _printk(const char *fmt, ...)
{
	(void)fmt;
	return 0;
}

/* irq.c is not linked here; wifi_diag.c prints its counters. */
struct lkpi_irq_stats lkpi_irq_stats;

/* sched.c is not linked here; the dispatcher only needs the hold calls to exist. */
void lkpi_work_hold(void)
{
}

void lkpi_work_release(void)
{
}

/* time.c is not linked here: wifi_diag.c prints the invalid-clock counter and the restart service ticks the clock. */
unsigned int lkpi_clock_invalid;

void lkpi_time_tick(void)
{
}

int main_entry(void)
{
	priv_area();
	rx_rings();
	out_num("checks=", checks);
	out_num("failures=", failures);
	return failures ? 1 : 0;
}

void _start(void)
{
	sys3(SYS_EXIT, main_entry(), 0, 0);
	for (;;)
		;
}
