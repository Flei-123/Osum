#ifndef LKPI_FLOW_H
#define LKPI_FLOW_H

/* Cooperative flows: the shim's threads. There is one CPU and no preemption, so a flow gives the CPU away only when it
 * has to wait for a lock, a work item or an interrupt thread; everything between two waits stays atomic. The module's
 * own flow is the stack the kernel called in on, every deferred context (work item, interrupt thread) runs on a stack of
 * its own, so it can wait while the flow that started it goes on. The kernel serializes entry into the module. */
#include <linux/kernel.h>

struct lkpi_flow;

/* One wait. Embed it to carry more than `object`; it must stay valid while the wait lasts. */
struct lkpi_wait {
	bool (*blocked)(const struct lkpi_wait *wait);
	/* The flow that has to go on before `blocked` turns false, NULL when nobody in particular does. */
	struct lkpi_flow *(*holder)(const struct lkpi_wait *wait);
	const void *object; /* what is waited for, printed in a deadlock report */
	const char *name;
};

struct lkpi_flow *lkpi_flow_current(void);
/* True inside a work item or interrupt thread, false in the module's own flow. */
bool lkpi_flow_is_item(void);
/* Runs <run>(<arg>) on a stack of its own until it ends or has to wait. False when every stack is taken. */
bool lkpi_flow_start(void (*run)(void *arg), void *arg, const char *name);
/* Runs every parked flow that can go on, the one parked longest first. */
void lkpi_flows_resume(void);
/* Waits until the wait is over: an item parks, the module's flow runs deferred work meanwhile. False when it can never
 * end (a cycle of waits, or no end within the budget); the log then names what was waited for and who holds it. */
bool lkpi_flow_wait(const struct lkpi_wait *wait);
/* For the running flow: <forget> drops the owner's bookkeeping if the flow is ever abandoned. */
void lkpi_flow_on_abandon(void (*forget)(void *arg), void *arg);
/* A parked flow that must never run again because what it works on is going away. */
void lkpi_flow_abandon(struct lkpi_flow *flow);
/* For module init and exit, which have no later scheduling point: parked flows run to their end; one that cannot is
 * reported and abandoned. */
void lkpi_flows_drain(void);

/* flow_switch.c: the x86_64 stack switch. lkpi_stack_prepare() builds the first frame of a stack, <entry> never returns. */
void lkpi_stack_switch(void **save, void *load);
void *lkpi_stack_prepare(void *top, void (*entry)(void));

#endif
