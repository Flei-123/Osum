/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_KTHREAD_H
#define LKPI_LINUX_KTHREAD_H
#include <linux/sched.h>
#include <linux/err.h>
#include <linux/list.h>
#include <linux/spinlock.h>
#include <linux/numa.h>
#include <linux/workqueue.h>
struct task_struct *kthread_create_on_node(int (*threadfn)(void *data), void *data, int node, const char namefmt[], ...);
#define kthread_create(threadfn, data, namefmt, arg...) kthread_create_on_node(threadfn, data, NUMA_NO_NODE, namefmt, ##arg)
int wake_up_process(struct task_struct *p);
#define kthread_run(threadfn, data, namefmt, ...) ({ \
	struct task_struct *__k = kthread_create(threadfn, data, namefmt, ##__VA_ARGS__); \
	if (!IS_ERR(__k)) \
		wake_up_process(__k); \
	__k; })
int kthread_stop(struct task_struct *k);
bool kthread_should_stop(void);
void kthread_park(struct task_struct *k);
void kthread_unpark(struct task_struct *k);
bool kthread_should_park(void);
void kthread_parkme(void);

struct kthread_work;
typedef void (*kthread_work_func_t)(struct kthread_work *work);

struct kthread_worker {
	spinlock_t lock;
	struct list_head work_list;
	struct task_struct *task;
	struct kthread_work *current_work;
	/* Drains work_list from the shim work queue: there is no thread behind the worker. */
	struct work_struct drain;
};
struct kthread_work { struct list_head node; kthread_work_func_t func; struct kthread_worker *worker; int canceling; };
#define kthread_init_work(w, fn) do { INIT_LIST_HEAD(&(w)->node); (w)->func = (fn); (w)->worker = NULL; (w)->canceling = 0; } while (0)
struct kthread_worker *kthread_create_worker(unsigned int flags, const char namefmt[], ...);
bool kthread_queue_work(struct kthread_worker *worker, struct kthread_work *work);
void kthread_flush_work(struct kthread_work *work);
bool kthread_cancel_work_sync(struct kthread_work *work);
void kthread_flush_worker(struct kthread_worker *worker);
void kthread_destroy_worker(struct kthread_worker *worker);
#endif
