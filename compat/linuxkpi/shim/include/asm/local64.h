/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef _ASM_GENERIC_LOCAL64_H
#define _ASM_GENERIC_LOCAL64_H
/* Linux's generic local64 stands on per-CPU local_t (arch headers); the shim has no per-CPU data, so the 64-bit counter is a plain
 * word with atomic builtins. The guard name is the generic header's so the two can never both define local64_t. */
typedef struct { long long a; } local64_t;
#define LOCAL64_INIT(i) { (i) }
#define local64_read(l) __atomic_load_n(&(l)->a, __ATOMIC_RELAXED)
#define local64_set(l, i) __atomic_store_n(&(l)->a, (i), __ATOMIC_RELAXED)
#define local64_add(i, l) ((void)__atomic_add_fetch(&(l)->a, (i), __ATOMIC_RELAXED))
#define local64_sub(i, l) ((void)__atomic_sub_fetch(&(l)->a, (i), __ATOMIC_RELAXED))
#define local64_inc(l) local64_add(1, l)
#define local64_dec(l) local64_sub(1, l)
#define local64_xchg(l, n) __atomic_exchange_n(&(l)->a, (n), __ATOMIC_RELAXED)
static inline long long local64_cmpxchg(local64_t *l, long long old, long long new)
{
	__atomic_compare_exchange_n(&l->a, &old, new, false, __ATOMIC_RELAXED, __ATOMIC_RELAXED);
	return old;
}
#endif
