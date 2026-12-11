/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_HASHTABLE_H
#define LKPI_LINUX_HASHTABLE_H
#include <linux/list.h>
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
#endif
