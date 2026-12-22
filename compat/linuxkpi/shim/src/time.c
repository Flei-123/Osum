#include "lkpi_common.h"
#include <linux/delay.h>
#include <linux/time.h>
#include <linux/timekeeping.h>
#include <osum/osum_if.h>

#define LKPI_REAL_EPOCH_SECONDS 1767225600ULL
#define LKPI_CLOCK_STALL_READS 10000UL

volatile unsigned long jiffies;
u64 jiffies_64;
static u64 sub_tick_ns;
static bool advancing;
static u64 kernel_clock_base_ns;
static u64 kernel_clock_good_ns;
static bool kernel_clock_seen;
unsigned int lkpi_clock_invalid;

static u64 virtual_ns(void)
{
	return (u64)jiffies * LKPI_NS_PER_JIFFY + sub_tick_ns;
}

/* The kernel serves k_clock_ns() through its bound-module context, one global shared by all CPUs, so a read can be 0
 * while another CPU swaps the context. Used as is, the difference to the base wraps and pushes the shim clock forward
 * by the whole uptime: every driver timer expires at once (on the Surface the 30 s scan timeout fired 1.5 to 3.3 s
 * into a scan and iwlmvm forced an NMI on healthy firmware). A zero or backward read is replaced by the last valid
 * one; the kernel clock itself never runs backwards. */
static u64 kernel_clock_read_ns(void)
{
	u64 now = k_clock_ns();

	if (!now || now < kernel_clock_good_ns) {
		lkpi_clock_invalid++;
		return kernel_clock_good_ns;
	}
	kernel_clock_good_ns = now;
	return now;
}

static u64 kernel_elapsed_ns(void)
{
	u64 now = kernel_clock_read_ns();

	if (!now)
		return 0;
	if (!kernel_clock_seen) {
		kernel_clock_base_ns = now;
		kernel_clock_seen = true;
	}
	return now - kernel_clock_base_ns;
}

u64 lkpi_time_ns(void)
{
	u64 virt = virtual_ns();
	u64 real = kernel_elapsed_ns();

	return real > virt ? real : virt;
}

static void wait_real_ns(u64 ns)
{
	u64 start = kernel_clock_read_ns();
	u64 last = start;
	unsigned long stalled = 0;

	while (last - start < ns && stalled < LKPI_CLOCK_STALL_READS) {
		u64 now = kernel_clock_read_ns();

		stalled = now == last ? stalled + 1 : 0;
		last = now;
		__asm__ volatile("pause" ::: "memory");
	}
}

void lkpi_time_advance_ns(u64 ns, bool sleeping)
{
	u64 virt = virtual_ns();
	u64 target = virt + ns;
	u64 real = kernel_elapsed_ns();
	u64 total;
	u64 ticks;

	if (real > target)
		target = real;
	total = sub_tick_ns + (target - virt);
	ticks = total / LKPI_NS_PER_JIFFY;
	sub_tick_ns = total % LKPI_NS_PER_JIFFY;
	if (!ticks)
		return;
	jiffies += ticks;
	jiffies_64 = jiffies;
	if (advancing)
		return;
	advancing = true;
	lkpi_timers_run(jiffies);
	if (sleeping)
		lkpi_work_run();
	advancing = false;
}

/* There is no timer interrupt: jiffies move only when the shim is asked. Linux code busy-waits on them with cpu_relax() or
 * cond_resched() in the loop (i2c-algo-bit's sclhi), so both catch the clock up, or such a loop never ends. */
void lkpi_time_poll(void)
{
	lkpi_time_advance_ns(0, false);
}

void lkpi_time_sleep_ns(u64 ns)
{
	wait_real_ns(ns);
	lkpi_time_advance_ns(ns, true);
}

void lkpi_time_tick(void)
{
	lkpi_time_advance_ns(0, true);
	lkpi_work_run();
}

static void delay_ns(u64 ns)
{
	wait_real_ns(ns);
	lkpi_time_advance_ns(ns, false);
}

void udelay(unsigned long usecs)
{
	delay_ns((u64)usecs * NSEC_PER_USEC);
}

void mdelay(unsigned long msecs)
{
	delay_ns((u64)msecs * NSEC_PER_MSEC);
}

static void service_enabled_irq(void)
{
	if (lkpi_irq_poll_active())
		lkpi_softirq_run();
}

static unsigned int delay_locks;

void lkpi_delay_locks_add(int delta)
{
	delay_locks += delta;
}

static void sleep_servicing_irq(u64 ns)
{
	bool holds_work = delay_locks != 0;
	u64 slept = 0;

	if (holds_work)
		lkpi_work_hold();
	do {
		u64 slice = ns - slept < LKPI_NS_PER_JIFFY ? ns - slept : LKPI_NS_PER_JIFFY;

		service_enabled_irq();
		lkpi_time_sleep_ns(slice);
		slept += slice;
	} while (slept < ns);
	service_enabled_irq();
	if (holds_work)
		lkpi_work_release();
}

/* i2c-algo-bit yields between address tries while the modeset locks are held, so it counts as a delay, not as a wait. */
void yield(void)
{
	sleep_servicing_irq(LKPI_NS_PER_JIFFY);
}

void msleep(unsigned int msecs)
{
	sleep_servicing_irq((u64)msecs * NSEC_PER_MSEC);
}

/* No signal can arrive on a polled stack, so the sleep always runs to its end: 0 ms are left. */
unsigned long msleep_interruptible(unsigned int msecs)
{
	msleep(msecs);
	return 0;
}

void usleep_range(unsigned long min, unsigned long max)
{
	(void)max;
	sleep_servicing_irq((u64)min * NSEC_PER_USEC);
}

unsigned long round_jiffies(unsigned long j)
{
	return ((j + HZ - 1) / HZ) * HZ;
}

unsigned long round_jiffies_relative(unsigned long j)
{
	return round_jiffies(jiffies + j) - jiffies;
}

/* Linux's CLOCK_MONOTONIC is the kernel's: user space passes absolute deadlines (DRM_IOCTL_SYNCOBJ_WAIT), so ktime_get()
 * must not count from the module's first clock read as the jiffies do. */
static u64 monotonic_ns(void)
{
	u64 elapsed = lkpi_time_ns();

	/* lkpi_time_ns() takes the base on its first read: add it afterwards. */
	return elapsed + kernel_clock_base_ns;
}

ktime_t ktime_get(void)
{
	return monotonic_ns();
}

ktime_t ktime_get_boottime(void)
{
	return monotonic_ns();
}

ktime_t ktime_get_real(void)
{
	return lkpi_time_ns() + LKPI_REAL_EPOCH_SECONDS * NSEC_PER_SEC;
}

/* The shim clock is never slewed (no NTP), so the raw hardware clock and the monotonic one are the same reading. */
ktime_t ktime_get_raw(void)
{
	return monotonic_ns();
}

u64 ktime_get_raw_ns(void)
{
	return monotonic_ns();
}

u64 ktime_get_raw_fast_ns(void)
{
	return monotonic_ns();
}

u64 local_clock(void)
{
	return lkpi_time_ns();
}

u64 ktime_get_mono_fast_ns(void)
{
	return ktime_get_ns();
}

u64 ktime_get_ns(void)
{
	return monotonic_ns();
}

u64 ktime_get_boottime_ns(void)
{
	return monotonic_ns();
}

u64 ktime_get_real_ns(void)
{
	return ktime_get_real();
}

time64_t ktime_get_real_seconds(void)
{
	return ktime_get_real_ns() / NSEC_PER_SEC;
}

time64_t ktime_get_boottime_seconds(void)
{
	return monotonic_ns() / NSEC_PER_SEC;
}

struct timespec64 ns_to_timespec64(s64 nsec)
{
	struct timespec64 ts = { nsec / NSEC_PER_SEC, nsec % NSEC_PER_SEC };

	return ts;
}

void ktime_get_real_ts64(struct timespec64 *ts)
{
	*ts = ns_to_timespec64(ktime_get_real_ns());
}

void ktime_get_boottime_ts64(struct timespec64 *ts)
{
	*ts = ns_to_timespec64(monotonic_ns());
}
