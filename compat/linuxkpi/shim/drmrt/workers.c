// SPDX-License-Identifier: GPL-2.0-only
// Worker-style deferral for the DRM drivers on the serialized shim: kthread workers, rcu_work, PM QoS requests and the
// cpufreq policy lookup. There is no thread behind a kthread_worker: its list is drained by an ordinary shim work item
// (src/workqueue.c), so a worker's items run at the same points as every other deferred item and never overlap a driver op.
#include <linux/cpufreq.h>
#include <linux/kthread.h>
#include <linux/pm_qos.h>
#include <linux/rcupdate.h>
#include <linux/sched.h>
#include <linux/slab.h>
#include <linux/workqueue.h>

static void worker_run_one(struct kthread_worker *worker)
{
	struct kthread_work *work = list_first_entry(&worker->work_list, struct kthread_work, node);
	struct kthread_work *outer = worker->current_work;

	list_del_init(&work->node);
	worker->current_work = work;
	work->func(work);
	worker->current_work = outer;
}

static void worker_drain(struct work_struct *drain)
{
	struct kthread_worker *worker = container_of(drain, struct kthread_worker, drain);

	while (!list_empty(&worker->work_list))
		worker_run_one(worker);
}

struct kthread_worker *kthread_create_worker(unsigned int flags, const char namefmt[], ...)
{
	struct kthread_worker *worker;

	(void)flags;
	(void)namefmt;
	worker = kzalloc(sizeof(*worker), GFP_KERNEL);
	if (!worker)
		return ERR_PTR(-ENOMEM);
	spin_lock_init(&worker->lock);
	INIT_LIST_HEAD(&worker->work_list);
	INIT_WORK(&worker->drain, worker_drain);
	worker->task = current;
	return worker;
}

bool kthread_queue_work(struct kthread_worker *worker, struct kthread_work *work)
{
	if (work->canceling || !list_empty(&work->node))
		return false;
	work->worker = worker;
	list_add_tail(&work->node, &worker->work_list);
	queue_work(system_unbound_wq, &worker->drain);
	return true;
}

/* From inside the worker's own drain the next item runs here; from anywhere else the drain item is flushed, which also
 * waits for an item that is waiting for a lock. False when nothing more can be done. */
static bool worker_advance(struct kthread_worker *worker)
{
	if (current_work() != &worker->drain)
		return flush_work(&worker->drain);
	if (list_empty(&worker->work_list))
		return false;
	worker_run_one(worker);
	return true;
}

/* Items run in queue order, so everything ahead of `work` finishes first, as on a real worker thread. */
void kthread_flush_work(struct kthread_work *work)
{
	struct kthread_worker *worker = work->worker;

	while (worker && (!list_empty(&work->node) || worker->current_work == work))
		if (!worker_advance(worker))
			return;
}

void kthread_flush_worker(struct kthread_worker *worker)
{
	while (!list_empty(&worker->work_list) || worker->current_work)
		if (!worker_advance(worker))
			return;
}

/* As in Linux, the item cannot be queued again while a running instance of it is waited for. */
bool kthread_cancel_work_sync(struct kthread_work *work)
{
	bool was_queued = !list_empty(&work->node);
	struct kthread_worker *worker = work->worker;

	list_del_init(&work->node);
	work->canceling++;
	if (worker && worker->current_work == work && current_work() != &worker->drain)
		flush_work(&worker->drain);
	work->canceling--;
	return was_queued;
}

void kthread_destroy_worker(struct kthread_worker *worker)
{
	kthread_flush_worker(worker);
	cancel_work_sync(&worker->drain);
	kfree(worker);
}

/* Linux queues the work from an RCU callback; rwork->wq doubles as the "already queued" flag until that callback ran. */
static void rcu_work_fire(struct rcu_head *head)
{
	struct rcu_work *rwork = container_of(head, struct rcu_work, rcu);
	struct workqueue_struct *wq = rwork->wq;

	rwork->wq = NULL;
	queue_work(wq, &rwork->work);
}

bool queue_rcu_work(struct workqueue_struct *wq, struct rcu_work *rwork)
{
	if (rwork->wq)
		return false;
	rwork->wq = wq;
	call_rcu(&rwork->rcu, rcu_work_fire);
	return true;
}

/* No cpuidle governor exists: the request is only recorded so request_active/update behave like Linux. */
void cpu_latency_qos_add_request(struct pm_qos_request *req, s32 value)
{
	req->value = value;
	req->active = true;
}

void cpu_latency_qos_update_request(struct pm_qos_request *req, s32 new_value)
{
	if (req->active)
		req->value = new_value;
}

void cpu_latency_qos_remove_request(struct pm_qos_request *req)
{
	req->active = false;
	req->value = PM_QOS_DEFAULT_VALUE;
}

bool cpu_latency_qos_request_active(struct pm_qos_request *req)
{
	return req->active;
}

/* No cpufreq driver: Linux returns NULL for a CPU without a policy and callers (i915 RPS boost) handle it. */
struct cpufreq_policy *cpufreq_cpu_get(unsigned int cpu)
{
	(void)cpu;
	return NULL;
}

void cpufreq_cpu_put(struct cpufreq_policy *policy)
{
	(void)policy;
}
