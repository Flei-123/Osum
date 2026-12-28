/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PREEMPT_H
#define LKPI_LINUX_PREEMPT_H
#include <linux/types.h>
#include <linux/kernel.h>
/* One CPU, no kernel preemption inside a module call: the markers only keep the compiler honest. */
#define preempt_disable() barrier()
#define preempt_enable() barrier()
#define preempt_enable_no_resched() barrier()
#define preempt_count() 0
#define preemptible() 1
#define migrate_disable() do { } while (0)
#define migrate_enable() do { } while (0)
#define in_hardirq() 0
#define in_nmi() 0
#define in_irq() 0
#define in_serving_softirq() 0
#define irqs_disabled() 0
/* A polled interrupt handler runs on the caller's stack and may sleep-free only; nothing here needs to tell them apart. */
#define in_interrupt() 0
#define in_softirq() 0
#define in_atomic() 0
#define in_task() 1
void pagefault_disable(void);
void pagefault_enable(void);
#endif
