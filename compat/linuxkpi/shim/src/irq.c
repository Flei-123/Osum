#include "flow.h"
#include "lkpi_common.h"
#include <linux/interrupt.h>
#include <linux/irq.h>

#define LKPI_IRQ_MAX 16

struct irq_slot {
	unsigned int irq;
	irq_handler_t handler;
	irq_handler_t thread_fn;
	void *dev_id;
	const char *name;
	struct lkpi_flow *thread; /* the flow of the thread_fn while it runs */
	bool thread_wanted;
	bool thread_running;
	bool used;
	bool active;
};

struct irq_claim {
	unsigned int irq;
	void *dev_id;
};

static struct irq_slot slots[LKPI_IRQ_MAX];
static bool polling;
struct lkpi_irq_stats lkpi_irq_stats;

/* A threaded handler runs on a flow of its own, so it can wait for a lock that the interrupted flow holds. As with
 * IRQF_ONESHOT its slot is not served again while it runs. */
static void forget_thread(void *arg)
{
	((struct irq_slot *)arg)->thread_running = false;
}

static void run_thread(void *arg)
{
	struct irq_slot *slot = arg;

	slot->thread = lkpi_flow_current();
	lkpi_flow_on_abandon(forget_thread, slot);
	slot->thread_fn(slot->irq, slot->dev_id);
	slot->thread_running = false;
}

static void run_wanted_threads(void)
{
	unsigned int i;

	for (i = 0; i < LKPI_IRQ_MAX; i++) {
		struct irq_slot *slot = &slots[i];

		if (!slot->used || !slot->thread_wanted || slot->thread_running)
			continue;
		slot->thread_wanted = false;
		slot->thread_running = true;
		if (lkpi_flow_start(run_thread, slot, slot->name)) {
			lkpi_irq_stats.thread++;
			continue;
		}
		slot->thread_running = false; /* every stack is taken: the next poll tries again */
		slot->thread_wanted = true;
	}
}

static bool thread_busy(const struct lkpi_wait *wait)
{
	return ((const struct irq_slot *)wait->object)->thread_running;
}

static struct lkpi_flow *thread_flow(const struct lkpi_wait *wait)
{
	return ((const struct irq_slot *)wait->object)->thread;
}

/* As in Linux, the caller goes on only when the thread is done. One that cannot finish is dropped: what it works on may
 * go away next. */
static void wait_for_thread(struct irq_slot *slot)
{
	const struct lkpi_wait wait = { thread_busy, thread_flow, slot, slot->name };

	if (!slot->thread_running || slot->thread == lkpi_flow_current())
		return;
	if (!lkpi_flow_wait(&wait))
		lkpi_flow_abandon(slot->thread);
}

int request_threaded_irq(unsigned int irq, irq_handler_t handler, irq_handler_t thread_fn, unsigned long flags,
			 const char *name, void *dev)
{
	unsigned int i;

	(void)flags;
	if (!handler && !thread_fn)
		return -EINVAL;
	for (i = 0; i < LKPI_IRQ_MAX; i++) {
		if (slots[i].used || slots[i].thread_running)
			continue;
		slots[i].irq = irq;
		slots[i].handler = handler;
		slots[i].thread_fn = thread_fn;
		slots[i].dev_id = dev;
		slots[i].name = name ? name : "irq thread";
		slots[i].thread_wanted = false;
		slots[i].active = false;
		slots[i].used = true;
		return 0;
	}
	return -ENOSPC;
}

void free_irq(unsigned int irq, void *dev)
{
	unsigned int i;

	for (i = 0; i < LKPI_IRQ_MAX; i++) {
		if (!slots[i].used || slots[i].irq != irq || slots[i].dev_id != dev)
			continue;
		slots[i].used = false;
		slots[i].thread_wanted = false;
		wait_for_thread(&slots[i]);
	}
}

void devm_free_irq(struct device *dev, unsigned int irq, void *dev_id)
{
	(void)dev;
	free_irq(irq, dev_id);
}

static void claim_release(void *payload)
{
	struct irq_claim *claim = payload;

	free_irq(claim->irq, claim->dev_id);
}

int devm_request_threaded_irq(struct device *dev, unsigned int irq, irq_handler_t handler, irq_handler_t thread_fn,
			      unsigned long flags, const char *name, void *dev_id)
{
	struct irq_claim *claim;
	int rc = request_threaded_irq(irq, handler, thread_fn, flags, name, dev_id);

	if (rc)
		return rc;
	claim = lkpi_devres_alloc(dev, sizeof(*claim), claim_release);
	if (!claim) {
		free_irq(irq, dev_id);
		return -ENOMEM;
	}
	claim->irq = irq;
	claim->dev_id = dev_id;
	return 0;
}

void disable_irq(unsigned int irq)
{
	(void)irq;
}

void enable_irq(unsigned int irq)
{
	(void)irq;
}

int request_irq(unsigned int irq, irq_handler_t handler, unsigned long flags, const char *name, void *dev)
{
	return request_threaded_irq(irq, handler, NULL, flags, name, dev);
}

void synchronize_irq(unsigned int irq)
{
	unsigned int i;

	for (i = 0; i < LKPI_IRQ_MAX; i++)
		if (slots[i].used && slots[i].irq == irq)
			wait_for_thread(&slots[i]);
}

void synchronize_hardirq(unsigned int irq)
{
	synchronize_irq(irq);
}

#define LKPI_IRQ_DESC_BASE 256U
#define LKPI_IRQ_DESC_MAX 32U

struct irq_desc {
	unsigned int irq;
	bool used;
	const struct irq_chip *chip;
	irq_flow_handler_t handle_irq;
	void *chip_data;
	const char *name;
};

static struct irq_desc irq_descs[LKPI_IRQ_DESC_MAX];

static struct irq_desc *lookup_desc(unsigned int irq)
{
	if (irq < LKPI_IRQ_DESC_BASE || irq >= LKPI_IRQ_DESC_BASE + LKPI_IRQ_DESC_MAX)
		return NULL;
	if (!irq_descs[irq - LKPI_IRQ_DESC_BASE].used)
		return NULL;
	return &irq_descs[irq - LKPI_IRQ_DESC_BASE];
}

int irq_alloc_desc(int node)
{
	unsigned int i;

	(void)node;
	for (i = 0; i < LKPI_IRQ_DESC_MAX; i++) {
		if (irq_descs[i].used)
			continue;
		memset(&irq_descs[i], 0, sizeof(irq_descs[i]));
		irq_descs[i].used = true;
		irq_descs[i].irq = LKPI_IRQ_DESC_BASE + i;
		return (int)irq_descs[i].irq;
	}
	return -ENOSPC;
}

void irq_free_desc(unsigned int irq)
{
	struct irq_desc *desc = lookup_desc(irq);

	if (desc)
		desc->used = false;
}

void irq_set_chip_and_handler_name(unsigned int irq, const struct irq_chip *chip, irq_flow_handler_t handle, const char *name)
{
	struct irq_desc *desc = lookup_desc(irq);

	if (!desc)
		return;
	desc->chip = chip;
	desc->handle_irq = handle;
	desc->name = name;
}

int irq_set_chip_data(unsigned int irq, void *data)
{
	struct irq_desc *desc = lookup_desc(irq);

	if (!desc)
		return -EINVAL;
	desc->chip_data = data;
	return 0;
}

void handle_simple_irq(struct irq_desc *desc)
{
	unsigned int i;

	if (!desc)
		return;
	for (i = 0; i < LKPI_IRQ_MAX; i++) {
		struct irq_slot slot = slots[i];
		irqreturn_t result = IRQ_WAKE_THREAD;

		if (!slot.used || slot.irq != desc->irq || slot.thread_running)
			continue;
		if (slot.handler)
			result = slot.handler(slot.irq, slot.dev_id);
		if (result == IRQ_WAKE_THREAD && slot.thread_fn)
			slots[i].thread_wanted = true;
	}
	/* Chained from a polled handler, the poll runs the threads after all handlers. */
	if (!polling)
		run_wanted_threads();
}

int generic_handle_irq(unsigned int irq)
{
	struct irq_desc *desc = lookup_desc(irq);

	if (!desc)
		return -EINVAL;
	if (desc->handle_irq)
		desc->handle_irq(desc);
	return 0;
}

int generic_handle_irq_safe(unsigned int irq)
{
	return generic_handle_irq(irq);
}

int irq_set_affinity_hint(unsigned int irq, const void *mask)
{
	(void)irq;
	(void)mask;
	return 0;
}

void lkpi_irq_set_active(void *dev_id, bool active)
{
	unsigned int i;

	for (i = 0; i < LKPI_IRQ_MAX; i++) {
		if (slots[i].used && slots[i].dev_id == dev_id)
			slots[i].active = active;
	}
}

static bool poll_slots(bool active_only)
{
	bool serviced = false;
	unsigned int i;

	if (polling)
		return false;
	polling = true;
	lkpi_irq_stats.polls++;
	for (i = 0; i < LKPI_IRQ_MAX; i++) {
		struct irq_slot slot = slots[i];
		irqreturn_t result = IRQ_WAKE_THREAD;

		if (!slot.used || (active_only && !slot.active))
			continue;
		if (slot.thread_running)
			continue;
		serviced = true;
		if (slot.handler) {
			lkpi_irq_stats.handler++;
			result = slot.handler(slot.irq, slot.dev_id);
		}
		if (result == IRQ_WAKE_THREAD && slot.thread_fn)
			slots[i].thread_wanted = true;
	}
	polling = false;
	run_wanted_threads();
	return serviced;
}

void lkpi_irq_poll(void)
{
	poll_slots(false);
}

bool lkpi_irq_poll_active(void)
{
	return poll_slots(true);
}
