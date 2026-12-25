// SPDX-License-Identifier: GPL-2.0-only
// Harness of the flow tests: the kernel the shim needs (a clock that advances, the console) and the case dispatch.
// Every case runs in its own process, so a case that hangs or halts is seen by the gate and takes no other with it.
#define HOSTRT_WITH_ARGS
#include "../hosttest/hostrt.h"
#include "../shim/src/lkpi_common.h"
#include <linux/delay.h>
#include <osum/osum_if.h>
#include "flowtest.h"

#define CLOCK_STEP_NS 2000ULL
#define LOG_BYTES (64 * 1024)

static char log_text[LOG_BYTES];
static size_t log_used;
static int warnings;

static const char *find(const char *text, const char *needle)
{
	size_t i;

	for (; *text; text++) {
		for (i = 0; needle[i] && text[i] == needle[i]; i++)
			;
		if (!needle[i])
			return text;
	}
	return NULL;
}

void k_puts(const char *text)
{
	size_t length = 0;

	while (text[length])
		length++;
	out(text);
	if (find(text, "WARNING"))
		warnings++;
	if (log_used + length < sizeof(log_text)) {
		memcpy(log_text + log_used, text, length);
		log_used += length;
	}
}

/* printk.c needs it; hostrt.h only has memset and memcpy. */
size_t strlen(const char *text)
{
	size_t length = 0;

	while (text[length])
		length++;
	return length;
}

/* The units under test name these; none of their paths runs here. */
int oops_in_progress;

void *lkpi_devres_alloc(struct device *dev, size_t size, void (*release)(void *payload))
{
	return NULL;
}

/* Time only passes when somebody reads the clock, so a wait in the shim ends after a bounded number of reads. */
unsigned long long k_clock_ns(void)
{
	static unsigned long long now = 1;

	now += CLOCK_STEP_NS;
	return now;
}

void flow_check(bool cond, const char *name)
{
	check(cond, "flow: ", name);
}

int flow_take_warnings(void)
{
	int taken = warnings;

	warnings = 0;
	return taken;
}

bool flow_log_has(const char *needle)
{
	return find(log_text, needle) != NULL;
}

/* Several jiffies: a sleep shorter than one tick runs no deferred work. */
void flow_settle(void)
{
	msleep(20);
}

#define CASE_ENTRY(name) { #name, case_##name },
static const struct {
	const char *name;
	void (*run)(void);
} cases[] = { FLOW_CASES(CASE_ENTRY) };

static void list_cases(void)
{
	size_t i;

	for (i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
		out(cases[i].name);
		out("\n");
	}
}

static bool same(const char *a, const char *b)
{
	while (*a && *a == *b)
		a++, b++;
	return *a == *b;
}

int harness_main(long argc, char **argv)
{
	size_t i;

	if (argc != 2) {
		out("usage: flowtest <case>|list\n");
		return 2;
	}
	if (same(argv[1], "list")) {
		list_cases();
		return 0;
	}
	for (i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
		if (!same(argv[1], cases[i].name))
			continue;
		cases[i].run();
		out("flow: checks=");
		out_num(passed + failed);
		out(" failures=");
		out_num(failed);
		out("\n");
		return failed != 0;
	}
	out("unknown case\n");
	return 2;
}
