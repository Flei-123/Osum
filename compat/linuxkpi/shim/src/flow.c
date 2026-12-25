// SPDX-License-Identifier: GPL-2.0-only
// The flows: start, park, resume, and the one wait that locks, work flushes and interrupt threads share (see flow.h). A
// wait that can never end is found at once when the waits form a cycle, else after LKPI_LOCK_BUDGET_TICKS.
#include "flow.h"
#include "lkpi_common.h"
#include <linux/jiffies.h>
#include <linux/wait.h>

#define LKPI_FLOW_COUNT 8
/* The size of a kernel task stack: the items run the same driver code, and this kernel's interrupts use whatever stack
 * they hit (measured 44 KiB deep, docs/R348-BOOT-UD.md). */
#define LKPI_FLOW_STACK_BYTES (128 * 1024)
#define LKPI_FLOW_STACK_WORDS (LKPI_FLOW_STACK_BYTES / sizeof(u64))
/* Below the kernel's 45 s bind deadline, above the longest legal hold (a modeset or a firmware load). */
#define LKPI_LOCK_BUDGET_TICKS (10UL * HZ)
#define STACK_CANARY 0x51ac4b0771e5aafeULL

enum flow_state { FLOW_FREE, FLOW_RUNNING, FLOW_PARKED, FLOW_ABANDONED };

struct lkpi_flow {
	void *sp;
	struct lkpi_flow *resumer;
	void (*run)(void *arg);
	void *arg;
	void (*forget)(void *arg);
	void *forget_arg;
	const char *name;
	const struct lkpi_wait *wait;
	unsigned long parked_order;
	unsigned long parked_since;
	bool reported;
	enum flow_state state;
};

static struct lkpi_flow module_flow = { .name = "module call", .state = FLOW_RUNNING };
static struct lkpi_flow flows[LKPI_FLOW_COUNT];
static struct lkpi_flow *running = &module_flow;
static unsigned long park_order;
/* In the module image on purpose: the kernel's fault guard accepts a stack outside the call's own only there. */
static u64 stacks[LKPI_FLOW_COUNT][LKPI_FLOW_STACK_WORDS] __attribute__((aligned(16)));

struct lkpi_flow *lkpi_flow_current(void)
{
	return running;
}

bool lkpi_flow_is_item(void)
{
	return running != &module_flow;
}

static u64 *stack_of(const struct lkpi_flow *flow)
{
	return stacks[flow - flows];
}

static void switch_to(struct lkpi_flow *next)
{
	struct lkpi_flow *me = running;

	running = next;
	next->state = FLOW_RUNNING;
	lkpi_stack_switch(&me->sp, next->sp);
}

/* The running item gives the CPU back to the flow that started or resumed it. */
static void leave(enum flow_state state)
{
	struct lkpi_flow *me = running;

	me->state = state;
	switch_to(me->resumer);
}

static void flow_entry(void)
{
	running->run(running->arg);
	leave(FLOW_FREE);
	__builtin_unreachable();
}

/* Runs <flow> until it ends or parks. A stack that ran over is not survivable. */
static void enter(struct lkpi_flow *flow)
{
	/* The flows share one task: a wake-up meant for the caller must survive what the other flow sleeps meanwhile. */
	bool woken = lkpi_task_woken;

	flow->resumer = running;
	switch_to(flow);
	lkpi_task_woken |= woken;
	if (stack_of(flow)[0] != STACK_CANARY)
		lkpi_halt(__FILE__, __LINE__);
}

static struct lkpi_flow *free_slot(void)
{
	int i;

	for (i = 0; i < LKPI_FLOW_COUNT; i++)
		if (flows[i].state == FLOW_FREE)
			return &flows[i];
	return NULL;
}

bool lkpi_flow_start(void (*run)(void *arg), void *arg, const char *name)
{
	struct lkpi_flow *flow = free_slot();

	if (!flow)
		return false;
	flow->run = run;
	flow->arg = arg;
	flow->forget = NULL;
	flow->name = name ? name : "deferred work";
	flow->wait = NULL;
	flow->reported = false;
	stack_of(flow)[0] = STACK_CANARY;
	flow->sp = lkpi_stack_prepare(stack_of(flow) + LKPI_FLOW_STACK_WORDS, flow_entry);
	enter(flow);
	return true;
}

static bool is_blocked(const struct lkpi_wait *wait)
{
	return wait->blocked(wait);
}

static void report(const struct lkpi_flow *waiter)
{
	const struct lkpi_wait *wait = waiter->wait;
	const struct lkpi_flow *holder = wait->holder(wait);

	_printk("lkpi: deadlock: %s waits for %s (%p), held by %s\n", waiter->name, wait->name ? wait->name : "a lock",
		wait->object, holder ? holder->name : "nobody in particular");
}

/* The parked flow that can go on and has waited longest. One that waits beyond the budget is reported once here, so that
 * an item nobody waits for does not stay silent. */
static struct lkpi_flow *next_ready(void)
{
	struct lkpi_flow *best = NULL;
	int i;

	for (i = 0; i < LKPI_FLOW_COUNT; i++) {
		struct lkpi_flow *flow = &flows[i];

		if (flow->state != FLOW_PARKED)
			continue;
		if (is_blocked(flow->wait)) {
			if (!flow->reported && time_after(jiffies, flow->parked_since + LKPI_LOCK_BUDGET_TICKS)) {
				report(flow);
				flow->reported = true;
			}
			continue;
		}
		if (!best || flow->parked_order < best->parked_order)
			best = flow;
	}
	return best;
}

void lkpi_flows_resume(void)
{
	struct lkpi_flow *flow;

	while ((flow = next_ready()) != NULL)
		enter(flow);
}

/* Follows holder, what that one waits for, its holder ... back to <start>: then none of them can ever go on. An abandoned
 * flow ends the chain: what its wait points at may be gone. */
static bool closes_cycle(const struct lkpi_flow *start)
{
	const struct lkpi_flow *at = start;
	int hops;

	for (hops = 0; hops <= LKPI_FLOW_COUNT; hops++) {
		if (at->state == FLOW_ABANDONED || !at->wait || !is_blocked(at->wait))
			return false;
		at = at->wait->holder(at->wait);
		if (!at || at == start)
			return at == start;
	}
	return false;
}

bool lkpi_flow_wait(const struct lkpi_wait *wait)
{
	struct lkpi_flow *me = running;
	const struct lkpi_wait *outer = me->wait;
	unsigned long until = jiffies + LKPI_LOCK_BUDGET_TICKS;
	bool over = true;

	me->wait = wait;
	me->parked_since = jiffies;
	while (is_blocked(wait)) {
		if (closes_cycle(me) || time_after(jiffies, until)) {
			report(me);
			over = false;
			break;
		}
		if (me == &module_flow) {
			lkpi_wait_slice(NULL, 1);
		} else {
			me->parked_order = ++park_order;
			leave(FLOW_PARKED);
		}
	}
	me->wait = outer;
	return over;
}

void lkpi_flow_on_abandon(void (*forget)(void *arg), void *arg)
{
	running->forget = forget;
	running->forget_arg = arg;
}

void lkpi_flow_abandon(struct lkpi_flow *flow)
{
	if (flow->state != FLOW_PARKED)
		return;
	flow->state = FLOW_ABANDONED;
	if (flow->forget)
		flow->forget(flow->forget_arg);
}

static bool any_parked(const struct lkpi_wait *wait)
{
	int i;

	for (i = 0; i < LKPI_FLOW_COUNT; i++)
		if (flows[i].state == FLOW_PARKED)
			return true;
	return false;
}

static struct lkpi_flow *no_holder(const struct lkpi_wait *wait)
{
	return NULL;
}

void lkpi_flows_drain(void)
{
	static const struct lkpi_wait parked = { .blocked = any_parked, .holder = no_holder, .name = "parked work" };
	int i;

	if (lkpi_flow_wait(&parked))
		return;
	for (i = 0; i < LKPI_FLOW_COUNT; i++) {
		if (flows[i].state != FLOW_PARKED)
			continue;
		report(&flows[i]);
		lkpi_flow_abandon(&flows[i]);
	}
}
