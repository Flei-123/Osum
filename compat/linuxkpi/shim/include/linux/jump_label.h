/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_JUMP_LABEL_H
#define LKPI_LINUX_JUMP_LABEL_H
#include <linux/types.h>
/* No code patching in the shim: a static key is a plain flag the branch macros test. */
struct static_key { int enabled; };
struct static_key_true { struct static_key key; };
struct static_key_false { struct static_key key; };
#define DEFINE_STATIC_KEY_TRUE(name) struct static_key_true name = { { 1 } }
#define DEFINE_STATIC_KEY_FALSE(name) struct static_key_false name = { { 0 } }
#define static_branch_likely(x) ((x)->key.enabled != 0)
#define static_branch_unlikely(x) ((x)->key.enabled != 0)
#define static_branch_enable(x) ((void)((x)->key.enabled = 1))
#define static_branch_disable(x) ((void)((x)->key.enabled = 0))
#endif
