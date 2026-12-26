/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_WAIT_H
#define LKPI_LINUX_WAIT_H
#include <linux/spinlock.h>
#include <linux/list.h>
#include <linux/jiffies.h>
#include <linux/bitops.h>
#include <linux/lockdep_types.h>
typedef struct wait_queue_head { spinlock_t lock; struct list_head head; } wait_queue_head_t;
#define DECLARE_WAIT_QUEUE_HEAD(n) wait_queue_head_t n = { .lock = { 0 }, .head = LIST_HEAD_INIT(n.head) }
#define init_waitqueue_head(q) do { spin_lock_init(&(q)->lock); INIT_LIST_HEAD(&(q)->head); } while (0)
#define LKPI_WAIT_BUDGET_TICKS (30UL * HZ)
long lkpi_wait_slice(wait_queue_head_t *q, long timeout);
void __init_waitqueue_head(struct wait_queue_head *wq_head, const char *name, struct lock_class_key *key);
void __wake_up(struct wait_queue_head *wq_head, unsigned int mode, int nr_exclusive, void *key);
void wake_up(wait_queue_head_t *q);
#define wake_up_all(q) __wake_up(q, 3 /* TASK_NORMAL */, 0, NULL)
#define wake_up_interruptible(q) wake_up(q)
#define wake_up_interruptible_all(q) wake_up_all(q)
#define wake_up_all_locked(q) wake_up_all(q)
#define wait_event_timeout(q, cond, to) ({ \
	long __left = (to); \
	while (!(cond) && __left > 0) __left = lkpi_wait_slice(&(q), __left); \
	(cond) ? (__left > 0 ? __left : 1) : 0; })
#define wait_event_interruptible_timeout(q, cond, to) ({ \
	long __left = (to); \
	while (!(cond) && __left > 0 && !signal_pending(current)) __left = lkpi_wait_slice(&(q), __left); \
	(cond) ? (__left > 0 ? __left : 1) : (__left > 0 ? -512L /* -ERESTARTSYS */ : 0L); })
#define wait_event(q, cond) do { \
	unsigned long __until = jiffies + LKPI_WAIT_BUDGET_TICKS; \
	while (!(cond) && time_before(jiffies, __until)) lkpi_wait_slice(&(q), 1); } while (0)
#define wait_event_interruptible(q, cond) ({ \
	unsigned long __until = jiffies + LKPI_WAIT_BUDGET_TICKS; \
	while (!(cond) && !signal_pending(current) && time_before(jiffies, __until)) lkpi_wait_slice(&(q), 1); \
	(cond) ? 0 : -512; })
#define wait_event_killable(q, cond) wait_event_interruptible(q, cond)
/* Linux drops q.lock while it sleeps; shim spinlocks never block (one polled stack), so polling with it held is safe. */
#define wait_event_interruptible_locked(q, cond) wait_event_interruptible(q, cond)
/* Wait-queue entries of the Linux API: the callbacks are shim runtime (declarations only until a user needs them). */
struct task_struct;
extern struct task_struct *current;
int signal_pending(struct task_struct *task);
struct wait_queue_entry;
typedef int (*wait_queue_func_t)(struct wait_queue_entry *wq_entry, unsigned int mode, int flags, void *key);
struct wait_queue_entry {
	unsigned int flags;
	void *private;
	wait_queue_func_t func;
	struct list_head entry;
};
typedef struct wait_queue_entry wait_queue_entry_t;
int default_wake_function(struct wait_queue_entry *wq_entry, unsigned int mode, int sync, void *key);
void add_wait_queue(struct wait_queue_head *wq_head, struct wait_queue_entry *wq_entry);
void add_wait_queue_exclusive(struct wait_queue_head *wq_head, struct wait_queue_entry *wq_entry);
void remove_wait_queue(struct wait_queue_head *wq_head, struct wait_queue_entry *wq_entry);
void prepare_to_wait(struct wait_queue_head *wq_head, struct wait_queue_entry *wq_entry, int state);
void finish_wait(struct wait_queue_head *wq_head, struct wait_queue_entry *wq_entry);
static inline void __add_wait_queue_entry_tail(struct wait_queue_head *wq_head, struct wait_queue_entry *wq_entry)
{
	list_add_tail(&wq_entry->entry, &wq_head->head);
}
static inline bool waitqueue_active(struct wait_queue_head *wq_head) { return !list_empty(&wq_head->head); }
int woken_wake_function(struct wait_queue_entry *wq_entry, unsigned int mode, int sync, void *key);
int autoremove_wake_function(struct wait_queue_entry *wq_entry, unsigned int mode, int sync, void *key);
long wait_woken(struct wait_queue_entry *wq_entry, unsigned int mode, long timeout);
#define DEFINE_WAIT_FUNC(name, function) \
	struct wait_queue_entry name = { .private = current, .func = function, .entry = LIST_HEAD_INIT(name.entry) }
#define DEFINE_WAIT(name) DEFINE_WAIT_FUNC(name, autoremove_wake_function)
#ifndef WQ_FLAG_EXCLUSIVE
#define WQ_FLAG_EXCLUSIVE 0x01
#endif
#ifndef WQ_FLAG_WOKEN
#define WQ_FLAG_WOKEN 0x02
#endif
#ifndef WQ_FLAG_CUSTOM
#define WQ_FLAG_CUSTOM 0x04
#endif
#ifndef WQ_FLAG_DONE
#define WQ_FLAG_DONE 0x08
#endif
#ifndef WQ_FLAG_PRIORITY
#define WQ_FLAG_PRIORITY 0x10
#endif
/* wait_bit.h: the shim has no hashed var waitqueues, the condition is polled and cmd (schedule()) yields. */
#define ___wait_var_event(var, condition, state, exclusive, ret, cmd) ({ \
	long __wv_ret = (ret); \
	while (!(condition)) { cmd; } \
	__wv_ret; })
#define wait_var_event(var, condition) ((void)___wait_var_event(var, condition, 0, 0, 0, schedule()))
struct wait_queue_head *__var_waitqueue(void *var);
void wake_up_bit(void *word, int bit);
int wait_on_bit(unsigned long *word, int bit, unsigned int mode);
static inline void wake_up_var(void *var) { wake_up(__var_waitqueue(var)); }
static inline void clear_and_wake_up_bit(int bit, unsigned long *word)
{
	clear_bit_unlock(bit, word);
	wake_up_bit(word, bit);
}
#define wait_var_event_killable(var, condition) ___wait_var_event(var, condition, 0, 0, 0, schedule())
/* Linux drops the lock around the sleep; the poll slice does the same so an interrupt handler that takes it can run. */
#define wait_event_lock_irq(q, cond, lock) do { \
	while (!(cond)) { spin_unlock_irq(&(lock)); lkpi_wait_slice(&(q), 1); spin_lock_irq(&(lock)); } } while (0)
#endif
