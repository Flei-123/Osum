/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SEQLOCK_H
#define LKPI_LINUX_SEQLOCK_H
#include <linux/atomic.h>
#include <linux/spinlock.h>
#include <linux/preempt.h>
#include <asm/processor.h>
/* Odd sequence = writer inside. The typed variants (seqcount_ww_mutex_t, ...) only differ by the lock Linux asserts on. */
typedef struct seqcount { unsigned int sequence; } seqcount_t;
typedef seqcount_t seqcount_spinlock_t;
typedef seqcount_t seqcount_mutex_t;
typedef seqcount_t seqcount_ww_mutex_t;
typedef struct { seqcount_t seqcount; spinlock_t lock; } seqlock_t;
#define SEQCNT_ZERO(name) { .sequence = 0 }
#define seqcount_init(s) do { (s)->sequence = 0; } while (0)
#define seqcount_spinlock_init(s, lock) seqcount_init(s)
#define seqcount_mutex_init(s, lock) seqcount_init(s)
#define seqcount_ww_mutex_init(s, lock) seqcount_init(s)
static inline unsigned int raw_read_seqcount(const seqcount_t *s) { unsigned int v = READ_ONCE(s->sequence); smp_rmb(); return v; }
static inline unsigned int read_seqcount_begin(const seqcount_t *s) { unsigned int v; while ((v = READ_ONCE(s->sequence)) & 1) cpu_relax(); smp_rmb(); return v; }
#define raw_read_seqcount_begin(s) read_seqcount_begin(s)
static inline int read_seqcount_retry(const seqcount_t *s, unsigned int start) { smp_rmb(); return READ_ONCE(s->sequence) != start; }
static inline void write_seqcount_begin(seqcount_t *s) { s->sequence++; smp_wmb(); }
static inline void write_seqcount_end(seqcount_t *s) { smp_wmb(); s->sequence++; }
static inline void raw_write_seqcount_begin(seqcount_t *s) { write_seqcount_begin(s); }
static inline void raw_write_seqcount_end(seqcount_t *s) { write_seqcount_end(s); }
static inline void raw_write_seqcount_barrier(seqcount_t *s) { s->sequence++; smp_wmb(); s->sequence++; }
static inline int raw_seqcount_begin(const seqcount_t *s) { return raw_read_seqcount(s) & ~1U; }
static inline unsigned int seqprop_sequence(const seqcount_t *s) { return READ_ONCE(s->sequence); }
static inline void write_seqcount_invalidate(seqcount_t *s) { smp_wmb(); s->sequence += 2; }
#define seqlock_init(sl) do { seqcount_init(&(sl)->seqcount); spin_lock_init(&(sl)->lock); } while (0)
static inline unsigned int read_seqbegin(const seqlock_t *sl) { return read_seqcount_begin(&sl->seqcount); }
static inline unsigned int read_seqretry(const seqlock_t *sl, unsigned int start) { return read_seqcount_retry(&sl->seqcount, start); }
static inline void write_seqlock(seqlock_t *sl) { spin_lock(&sl->lock); write_seqcount_begin(&sl->seqcount); }
static inline void write_sequnlock(seqlock_t *sl) { write_seqcount_end(&sl->seqcount); spin_unlock(&sl->lock); }
#endif
