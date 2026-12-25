// SPDX-License-Identifier: GPL-2.0-only
// The flows (shim/src/flow.c) as these tests play them: there is one stack here, a lock wait ends when the test's holder
// hook releases the lock, and without one it never ends. The real flows are tested by tools/lkpiflow.
#include "../../shim/src/flow.h"
#include "drmtest.h"

/* A holder that does not release the lock in this many calls is deadlocked. */
#define HOLDER_ROUNDS 64

static void (*holder_hook)(void);
static char only_flow;

void drmtest_on_lock_wait(void (*fn)(void))
{
	holder_hook = fn;
}

struct lkpi_flow *lkpi_flow_current(void)
{
	return (struct lkpi_flow *)&only_flow;
}

bool lkpi_flow_wait(const struct lkpi_wait *wait)
{
	int round;

	for (round = 0; round < HOLDER_ROUNDS && holder_hook && wait->blocked(wait); round++)
		holder_hook();
	return !wait->blocked(wait);
}
