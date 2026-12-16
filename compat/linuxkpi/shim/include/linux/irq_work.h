/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_IRQ_WORK_H
#define LKPI_LINUX_IRQ_WORK_H
#include <linux/llist.h>
struct __call_single_node {
	struct llist_node llist;
	unsigned int u_flags;
};
struct irq_work { struct __call_single_node node; unsigned long flags; void (*func)(struct irq_work *); };
#define init_irq_work(work, f) do { (work)->flags = 0; (work)->func = (f); } while (0)
bool irq_work_queue(struct irq_work *work);
void irq_work_sync(struct irq_work *work);
#endif
