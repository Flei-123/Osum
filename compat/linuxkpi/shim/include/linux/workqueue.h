/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_WORKQUEUE_H
#define LKPI_LINUX_WORKQUEUE_H
#include <linux/timer.h>
struct workqueue_struct;
/* `name` is the function's source name (deadlock reports), `seq` the order of queueing (flushes wait up to theirs),
 * `canceling` refuses requeueing while a cancel_*_sync() waits for the running instance. */
struct work_struct { void (*func)(struct work_struct *); unsigned long data; struct list_head entry; struct workqueue_struct *wq;
	const char *name; unsigned long long seq; unsigned int canceling; };
struct delayed_work { struct work_struct work; struct timer_list timer; struct workqueue_struct *wq; };
typedef void (*work_func_t)(struct work_struct *);
#define WQ_UNBOUND 2
#ifndef WQ_FREEZABLE
#define WQ_FREEZABLE 4
#endif
#ifndef WQ_CPU_INTENSIVE
#define WQ_CPU_INTENSIVE 32
#endif
#ifndef WQ_SYSFS
#define WQ_SYSFS 64
#endif
#define WQ_MAX_ACTIVE 512
#define WQ_UNBOUND_MAX_ACTIVE WQ_MAX_ACTIVE
#define WQ_MEM_RECLAIM 8
#define WQ_HIGHPRI 16
#define INIT_WORK(w, f) do { *(w) = (struct work_struct){ .func = (f), .name = #f }; INIT_LIST_HEAD(&(w)->entry); } while (0)
#define INIT_DELAYED_WORK(d, f) do { INIT_WORK(&(d)->work, f); timer_setup(&(d)->timer, NULL, 0); (d)->wq = NULL; } while (0)
#define INIT_WORK_ONSTACK(w, f) INIT_WORK(w, f)
#define INIT_DELAYED_WORK_ONSTACK(d, f) INIT_DELAYED_WORK(d, f)
#define INIT_RCU_WORK(w, f) INIT_WORK(&(w)->work, f)
#define __WORK_INITIALIZER(n, f) { .func = (f), .entry = LIST_HEAD_INIT((n).entry), .name = #f }
#define __DELAYED_WORK_INITIALIZER(n, f, tflags) { .work = __WORK_INITIALIZER((n).work, (f)) }
#define DECLARE_WORK(n, f) struct work_struct n = __WORK_INITIALIZER(n, f)
#define DECLARE_DELAYED_WORK(n, f) struct delayed_work n = { .work = __WORK_INITIALIZER(n.work, f) }
#define to_delayed_work(w) container_of(w, struct delayed_work, work)
#define work_pending(w) (!list_empty(&(w)->entry))
#define delayed_work_pending(w) work_pending(&(w)->work)
#define destroy_work_on_stack(w) do { } while (0)
#define destroy_delayed_work_on_stack(w) do { } while (0)
extern struct workqueue_struct *system_wq;
extern struct workqueue_struct *system_highpri_wq;
extern struct workqueue_struct *system_freezable_wq;
extern struct workqueue_struct *system_power_efficient_wq;
extern struct workqueue_struct *system_long_wq;
extern struct workqueue_struct *system_unbound_wq;
struct workqueue_struct *alloc_workqueue(const char *fmt, unsigned int flags, int max_active, ...);
#define alloc_ordered_workqueue(fmt, flags, args...) alloc_workqueue(fmt, (flags) | WQ_UNBOUND, 1, ##args)
#define create_singlethread_workqueue(name) alloc_ordered_workqueue("%s", WQ_MEM_RECLAIM, name)
void destroy_workqueue(struct workqueue_struct *wq);
bool queue_work(struct workqueue_struct *wq, struct work_struct *work);
bool queue_work_node(int node, struct workqueue_struct *wq, struct work_struct *work);
bool queue_delayed_work(struct workqueue_struct *wq, struct delayed_work *dwork, unsigned long delay);
bool mod_delayed_work(struct workqueue_struct *wq, struct delayed_work *dwork, unsigned long delay);
bool schedule_work(struct work_struct *work);
bool schedule_delayed_work(struct delayed_work *dwork, unsigned long delay);
bool cancel_work(struct work_struct *work);
bool cancel_work_sync(struct work_struct *work);
bool cancel_delayed_work(struct delayed_work *dwork);
bool cancel_delayed_work_sync(struct delayed_work *dwork);
bool flush_work(struct work_struct *work);
bool flush_delayed_work(struct delayed_work *dwork);
void flush_workqueue(struct workqueue_struct *wq);
void drain_workqueue(struct workqueue_struct *wq);
struct work_struct *current_work(void);
struct rcu_work {
	struct work_struct work;
	struct rcu_head rcu;
	struct workqueue_struct *wq;
};
bool queue_rcu_work(struct workqueue_struct *wq, struct rcu_work *rwork);
#endif
