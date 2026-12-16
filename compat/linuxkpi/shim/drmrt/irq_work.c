// SPDX-License-Identifier: GPL-2.0-only
// irq_work of the serialized shim runtime: there is no interrupt context to defer into, so queued work runs at once,
// on the caller's stack, which is the context the work function would have seen in a hard-IRQ-free configuration.
#include <linux/irq_work.h>

bool irq_work_queue(struct irq_work *work)
{
	work->func(work);
	return true;
}

void irq_work_sync(struct irq_work *work)
{
	(void)work;
}
