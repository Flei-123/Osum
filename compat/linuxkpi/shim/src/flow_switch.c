// SPDX-License-Identifier: GPL-2.0-only
// The stack switch of the flows (x86_64 System V): the callee-saved registers go on the stack being left, its stack
// pointer into *save. The kernel build uses no red zone and no vector registers, so nothing else is live across a switch.
#include "flow.h"

#define SAVED_REGISTERS 6
#define STACK_ALIGN 16UL

__attribute__((naked)) void lkpi_stack_switch(void **save, void *load)
{
	__asm__ volatile("pushq %rbp\n\tpushq %rbx\n\tpushq %r12\n\tpushq %r13\n\tpushq %r14\n\tpushq %r15\n\t"
			 "movq %rsp, (%rdi)\n\tmovq %rsi, %rsp\n\t"
			 "popq %r15\n\tpopq %r14\n\tpopq %r13\n\tpopq %r12\n\tpopq %rbx\n\tpopq %rbp\n\tret");
}

void *lkpi_stack_prepare(void *top, void (*entry)(void))
{
	u64 *sp = (u64 *)((unsigned long)top & ~(STACK_ALIGN - 1));
	int i;

	/* One padding word: after the `ret` into <entry> the stack must look as after a `call` (rsp % 16 == 8). */
	*--sp = 0;
	*--sp = (u64)(unsigned long)entry;
	for (i = 0; i < SAVED_REGISTERS; i++)
		*--sp = 0;
	return sp;
}
