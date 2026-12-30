// SPDX-License-Identifier: GPL-2.0-only
#pragma once

/* "opregion=<kind>": vbt (mailbox 4), rvda (external VBT), badvbt (broken signature). Without it the GPU names no table. */
int fake_opregion_select(const char *kind);
unsigned long long fake_opregion_asls(void);
/* What the kernel's k_gpu_opregion answers: 1 and a copy for the table the GPU names, else 0. */
unsigned long long fake_opregion_copy(unsigned long long phys, unsigned long long size, void *dst);
