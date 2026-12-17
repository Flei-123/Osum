// SPDX-License-Identifier: GPL-2.0-only
// CPU hotplug of the serialized shim: there is exactly one CPU and it never goes away, so a state needs no callback ever.
// lib/radix-tree.c registers one to free a dead CPU's node preload.
#include <linux/cpuhotplug.h>

int __cpuhp_setup_state(enum cpuhp_state state, const char *name, bool invoke, int (*startup)(unsigned int cpu),
			int (*teardown)(unsigned int cpu), bool multi_instance)
{
	(void)state;
	(void)name;
	(void)multi_instance;
	(void)teardown;
	/* A state set up with invoke=true would run startup for the boot CPU; the radix tree registers with nocalls. */
	return invoke && startup ? startup(0) : 0;
}
