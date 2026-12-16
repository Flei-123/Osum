/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_HASHTABLE_H
#define LKPI_LINUX_HASHTABLE_H
#include <linux/list.h>
#include <linux/hash.h>
#define DECLARE_HASHTABLE(name, bits) struct hlist_head name[1 << (bits)]
#define DEFINE_HASHTABLE(name, bits) struct hlist_head name[1 << (bits)] = { [0 ... ((1 << (bits)) - 1)] = HLIST_HEAD_INIT }
#define HASH_SIZE(name) (sizeof(name) / sizeof((name)[0]))
/* Golden-ratio multiplicative hash, the same constant Linux's hash_64 uses. */
#define hash_min(val, bits) ((unsigned int)(((unsigned long long)(val) * 0x61C8864680B583EBULL) >> (64 - (bits))))
static inline void __hash_init(struct hlist_head *ht, unsigned int sz) { unsigned int i; for (i = 0; i < sz; i++) INIT_HLIST_HEAD(&ht[i]); }
#define hash_init(hashtable) __hash_init(hashtable, HASH_SIZE(hashtable))
#define hash_add(hashtable, node, key) hlist_add_head(node, &hashtable[hash_min(key, __builtin_ctz(HASH_SIZE(hashtable)))])
#define hash_del(node) hlist_del_init(node)
#define hash_for_each_possible(name, obj, member, key) hlist_for_each_entry(obj, &name[hash_min(key, __builtin_ctz(HASH_SIZE(name)))], member)
#define hash_empty(hashtable) ({ unsigned int __i; bool __ret = true; for (__i = 0; __i < HASH_SIZE(hashtable); __i++) if (!hlist_empty(&(hashtable)[__i])) { __ret = false; break; } __ret; })
#define hash_for_each(name, bkt, obj, member) \
	for ((bkt) = 0, obj = NULL; obj == NULL && (bkt) < HASH_SIZE(name); (bkt)++) hlist_for_each_entry(obj, &name[bkt], member)
#define hash_for_each_safe(name, bkt, tmp, obj, member) \
	for ((bkt) = 0, obj = NULL; obj == NULL && (bkt) < HASH_SIZE(name); (bkt)++) hlist_for_each_entry_safe(obj, tmp, &name[bkt], member)
#define hash_for_each_possible_safe(name, obj, tmp, member, key) \
	hlist_for_each_entry_safe(obj, tmp, &name[hash_min(key, __builtin_ctz(HASH_SIZE(name)))], member)
#define hash_add_rcu(hashtable, node, key) hash_add(hashtable, node, key)
#define hash_del_rcu(node) hash_del(node)
#define hash_for_each_possible_rcu(name, obj, member, key) hash_for_each_possible(name, obj, member, key)
/* No RCU in the shim: the walk is the plain one. */
#define hash_for_each_rcu(name, bkt, obj, member) hash_for_each(name, bkt, obj, member)
#endif
