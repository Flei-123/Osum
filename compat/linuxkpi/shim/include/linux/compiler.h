/* SPDX-License-Identifier: GPL-2.0-only */
/* Forwarder: attribute and branch-hint macros live in types.h and kernel.h. */
#include <linux/types.h>
#include <linux/kernel.h>
/* Linux leaves deprecation unimplemented to keep builds quiet. */
#ifndef __deprecated
#define __deprecated
#ifndef noinline_for_stack
#define noinline_for_stack noinline
#endif
#endif
/* Diagnostic pragmas are build-time noise control only. */
#define __diag_push()
#define __diag_pop()
#define __diag_ignore_all(option, comment)
#define __diag_ignore(compiler, version, option, comment)
