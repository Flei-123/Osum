// SPDX-License-Identifier: GPL-2.0-only
// I/O ports for the harness. A module runs in ring 0 and uses in/out directly (i915 pokes the VGA registers after enabling a
// display power well); in a user process that faults. The handler plays an empty bus: reads give all ones, writes go nowhere.
#include "fake_ports.h"

#define SYS_RT_SIGACTION 13L
#define SIG_SEGV 11L
#define SA_SIGINFO 0x4UL
#define SA_RESTORER 0x04000000UL
#define SIGSET_BYTES 8L

/* x86-64 ucontext: the general registers start after uc_flags, uc_link and uc_stack. */
#define UC_REGS_OFFSET 40
#define REG_RAX 13
#define REG_RIP 16

#define PREFIX_OPERAND16 0x66

struct kernel_sigaction {
	void (*handler)(int sig, void *info, void *context);
	unsigned long flags;
	void (*restorer)(void);
	unsigned long mask;
};

/* The kernel returns from a handler through this; rt_sigreturn is syscall 15. */
void fake_ports_sigreturn(void);
__asm__(".text\n"
	"fake_ports_sigreturn:\n"
	"	mov $15, %rax\n"
	"	syscall\n");

static void set_action(struct kernel_sigaction *action)
{
	register long size __asm__("r10") = SIGSET_BYTES;
	long ret;

	__asm__ volatile("syscall" : "=a"(ret) : "0"(SYS_RT_SIGACTION), "D"(SIG_SEGV), "S"(action), "d"(0L), "r"(size)
			 : "rcx", "r11", "memory");
	(void)ret;
}

/* Length of the in/out instruction at `code`, 0 if it is none; *read_bits: how much of RAX an `in` fills. */
static int port_insn(const unsigned char *code, int *read_bits)
{
	int prefix = code[0] == PREFIX_OPERAND16;
	unsigned char op = code[prefix];
	int has_imm = op >= 0xE4 && op <= 0xE7;

	if (!has_imm && (op < 0xEC || op > 0xEF))
		return 0;
	*read_bits = 0;
	if (!(op & 2))
		*read_bits = !(op & 1) ? 8 : prefix ? 16 : 32;
	return prefix + 1 + has_imm;
}

static void on_fault(int sig, void *info, void *context)
{
	unsigned long long *regs = (unsigned long long *)((char *)context + UC_REGS_OFFSET);
	int read_bits, length = port_insn((const unsigned char *)regs[REG_RIP], &read_bits);

	(void)sig;
	(void)info;
	if (!length) {
		/* A real crash: back to the default action, the instruction faults again. */
		static struct kernel_sigaction fallback;

		set_action(&fallback);
		return;
	}
	if (read_bits)
		regs[REG_RAX] |= (1ULL << read_bits) - 1;
	regs[REG_RIP] += length;
}

void fake_ports_install(void)
{
	static struct kernel_sigaction action = { on_fault, SA_SIGINFO | SA_RESTORER, fake_ports_sigreturn, 0 };

	set_action(&action);
}
