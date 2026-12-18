// SPDX-License-Identifier: GPL-2.0-only
// Notifier chains (i915 reboot/acpi/oom hooks, display notifiers). One list per head, sorted by priority, highest first;
// equal priorities keep registration order, the rule of kernel/notifier.c that callers rely on.
#include <linux/notifier.h>
#include <linux/errno.h>

static int chain_register(struct notifier_block **head, struct notifier_block *nb)
{
	struct notifier_block **link;

	for (link = head; *link; link = &(*link)->next) {
		if (*link == nb)
			return -EEXIST;
	}
	for (link = head; *link && (*link)->priority >= nb->priority; link = &(*link)->next)
		;
	nb->next = *link;
	*link = nb;
	return 0;
}

static int chain_unregister(struct notifier_block **head, struct notifier_block *nb)
{
	struct notifier_block **link;

	for (link = head; *link; link = &(*link)->next) {
		if (*link == nb) {
			*link = nb->next;
			return 0;
		}
	}
	return -ENOENT;
}

/* Stops at the first callback that returns NOTIFY_STOP_MASK bits; that value is the result. */
static int chain_call(struct notifier_block *head, unsigned long val, void *data)
{
	int ret = NOTIFY_DONE;
	struct notifier_block *nb;

	for (nb = head; nb; nb = nb->next) {
		ret = nb->notifier_call(nb, val, data);
		if (ret & NOTIFY_STOP_MASK)
			break;
	}
	return ret;
}

int blocking_notifier_chain_register(struct blocking_notifier_head *nh, struct notifier_block *nb)
{
	return chain_register(&nh->head, nb);
}

int blocking_notifier_chain_unregister(struct blocking_notifier_head *nh, struct notifier_block *nb)
{
	return chain_unregister(&nh->head, nb);
}

int blocking_notifier_call_chain(struct blocking_notifier_head *nh, unsigned long val, void *v)
{
	return chain_call(nh->head, val, v);
}

int atomic_notifier_chain_register(struct atomic_notifier_head *nh, struct notifier_block *nb)
{
	return chain_register(&nh->head, nb);
}

int atomic_notifier_chain_unregister(struct atomic_notifier_head *nh, struct notifier_block *nb)
{
	return chain_unregister(&nh->head, nb);
}

int atomic_notifier_call_chain(struct atomic_notifier_head *nh, unsigned long val, void *v)
{
	return chain_call(nh->head, val, v);
}
