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
typedef void (*irq_flow_handler_t)(struct irq_desc *desc);
void handle_simple_irq(struct irq_desc *desc);
int irq_alloc_desc(int node);
void irq_free_desc(unsigned int irq);
void irq_set_chip_and_handler_name(unsigned int irq, const struct irq_chip *chip, irq_flow_handler_t handle, const char *name);
int irq_set_chip_data(unsigned int irq, void *data);
int generic_handle_irq(unsigned int irq);
int generic_handle_irq_safe(unsigned int irq);
#endif
