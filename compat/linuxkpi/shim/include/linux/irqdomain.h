/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_IRQDOMAIN_H
#define LKPI_LINUX_IRQDOMAIN_H
#include <linux/interrupt.h>
#include <linux/irq.h>
struct irq_domain;
struct device_node;
struct irq_fwspec;
enum irq_domain_bus_token { DOMAIN_BUS_ANY = 0, DOMAIN_BUS_WIRED, DOMAIN_BUS_GENERIC_MSI, DOMAIN_BUS_PCI_MSI };
struct irq_domain_ops {
	int (*match)(struct irq_domain *d, struct device_node *node, enum irq_domain_bus_token bus_token);
	int (*select)(struct irq_domain *d, struct irq_fwspec *fwspec, enum irq_domain_bus_token bus_token);
	int (*map)(struct irq_domain *d, unsigned int virq, irq_hw_number_t hw);
	void (*unmap)(struct irq_domain *d, unsigned int virq);
	int (*xlate)(struct irq_domain *d, struct device_node *node, const u32 *intspec, unsigned int intsize, unsigned long *out_hwirq, unsigned int *out_type);
};
struct irq_domain *irq_domain_add_linear(struct device_node *of_node, unsigned int size, const struct irq_domain_ops *ops, void *host_data);
void irq_domain_remove(struct irq_domain *host);
unsigned int irq_create_mapping(struct irq_domain *host, irq_hw_number_t hwirq);
void irq_dispose_mapping(unsigned int virq);
unsigned int irq_find_mapping(struct irq_domain *domain, irq_hw_number_t hwirq);
int generic_handle_domain_irq(struct irq_domain *domain, unsigned int hwirq);
#endif
