/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_IRQ_H
#define LKPI_LINUX_IRQ_H
#include <linux/interrupt.h>
struct irq_data;
struct irq_chip {
	const char *name;
	unsigned int (*irq_startup)(struct irq_data *data);
	void (*irq_shutdown)(struct irq_data *data);
	void (*irq_enable)(struct irq_data *data);
	void (*irq_disable)(struct irq_data *data);
	void (*irq_ack)(struct irq_data *data);
	void (*irq_mask)(struct irq_data *data);
	void (*irq_mask_ack)(struct irq_data *data);
	void (*irq_unmask)(struct irq_data *data);
	void (*irq_eoi)(struct irq_data *data);
	unsigned long flags;
};
typedef unsigned long irq_hw_number_t;
struct irq_desc;
void handle_simple_irq(struct irq_desc *desc);
#endif
