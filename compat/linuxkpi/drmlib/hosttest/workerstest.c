// SPDX-License-Identifier: GPL-2.0-only
// shim/drmrt/workers.c: kthread workers (queue order, flush, cancel, requeue), rcu_work after a grace period, PM QoS
// request state and the cpufreq lookup. The shim work queue (src/workqueue.c) is replaced by a recording stand-in.
#include <linux/cpufreq.h>
#include <linux/kthread.h>
#include <linux/pm_qos.h>
#include <linux/rcupdate.h>
#include <linux/slab.h>
#include <linux/workqueue.h>
#include <osum/drmrt.h>
#include "drmtest.h"

static struct workqueue_struct { int unused; } stub_wq;
struct workqueue_struct *system_unbound_wq = &stub_wq;
static struct work_struct *queued[8];
static int queued_count;

bool queue_work(struct workqueue_struct *wq, struct work_struct *work)
{
	(void)wq;
	for (int i = 0; i < queued_count; i++)
		if (queued[i] == work)
			return false;
	queued[queued_count++] = work;
	return true;
}

bool cancel_work_sync(struct work_struct *work)
{
	for (int i = 0; i < queued_count; i++) {
		if (queued[i] != work)
			continue;
		queued[i] = queued[--queued_count];
		return true;
	}
	return false;
}

static struct work_struct *running_stub;

static void run_stub_work(struct work_struct *work)
{
	running_stub = work;
	work->func(work);
	running_stub = NULL;
}

bool flush_work(struct work_struct *work)
{
	if (!cancel_work_sync(work))
		return false;
	run_stub_work(work);
	return true;
}

struct work_struct *current_work(void)
{
	return running_stub;
}

static void run_stub_queue(void)
{
	while (queued_count) {
		struct work_struct *work = queued[0];

		queued[0] = queued[--queued_count];
		run_stub_work(work);
	}
}

static int order[4], order_len;

static void record(struct kthread_work *work)
{
	order[order_len++] = (int)(work->canceling + 1); /* canceling is reused as a tag: 0..3 */
}

static void test_kthread_worker(void)
{
	struct kthread_worker *worker = kthread_create_worker(0, "test");
	struct kthread_work a, b;

	drmtest_check(!IS_ERR(worker) && worker, "kthread_create_worker returns a worker");
	kthread_init_work(&a, record);
	kthread_init_work(&b, record);
	b.canceling = 1;
	drmtest_check(kthread_queue_work(worker, &a) && kthread_queue_work(worker, &b) == false, "a work with canceling set is refused");
	b.canceling = 0;
	drmtest_check(!kthread_queue_work(worker, &a), "a queued work is not queued twice");
	drmtest_check(kthread_queue_work(worker, &b), "a second work queues behind the first");
	drmtest_check(queued_count == 1, "the worker is scheduled once, not once per work");
	order_len = 0;
	kthread_flush_work(&b);
	drmtest_check(order_len == 2, "flushing the last work first runs everything queued ahead of it");
	drmtest_check(list_empty(&a.node) && list_empty(&b.node), "run works leave the list");
	run_stub_queue();
	drmtest_check(order_len == 2, "the scheduled drain finds nothing left to run");
	kthread_queue_work(worker, &a);
	drmtest_check(kthread_cancel_work_sync(&a) && !kthread_cancel_work_sync(&a), "cancel reports whether the work was queued");
	order_len = 0;
	kthread_flush_worker(worker);
	drmtest_check(order_len == 0, "a cancelled work never runs");
	kthread_queue_work(worker, &a);
	kthread_queue_work(worker, &b);
	kthread_destroy_worker(worker);
	drmtest_check(order_len == 2 && queued_count == 0, "destroy runs what is queued and cancels its drain item");
}

static int rcu_work_runs;

static void rcu_work_fn(struct work_struct *work)
{
	(void)work;
	rcu_work_runs++;
}

static void test_rcu_work(void)
{
	struct rcu_work rwork = { .wq = NULL };

	INIT_WORK(&rwork.work, rcu_work_fn);
	drmtest_check(queue_rcu_work(system_unbound_wq, &rwork), "queue_rcu_work accepts an idle item");
	drmtest_check(!queue_rcu_work(system_unbound_wq, &rwork), "a second queue before the grace period is refused");
	drmtest_check(queued_count == 0, "the work is not queued before the grace period ends");
	lkpi_rcu_flush();
	drmtest_check(queued_count == 1, "the work is queued once the grace period ended");
	run_stub_queue();
	drmtest_check(rcu_work_runs == 1, "the work then runs");
	drmtest_check(queue_rcu_work(system_unbound_wq, &rwork), "the item can be queued again after it fired");
	lkpi_rcu_flush();
	run_stub_queue();
}

static void test_qos_and_cpufreq(void)
{
	struct pm_qos_request req = { .value = 0, .active = false };

	drmtest_check(!cpu_latency_qos_request_active(&req), "a fresh request is inactive");
	cpu_latency_qos_update_request(&req, 5);
	drmtest_check(!cpu_latency_qos_request_active(&req) && req.value == 0, "update of an inactive request does nothing");
	cpu_latency_qos_add_request(&req, 100);
	drmtest_check(cpu_latency_qos_request_active(&req) && req.value == 100, "add activates and records the value");
	cpu_latency_qos_update_request(&req, 7);
	drmtest_check(req.value == 7, "update changes the value");
	cpu_latency_qos_remove_request(&req);
	drmtest_check(!cpu_latency_qos_request_active(&req) && req.value == PM_QOS_DEFAULT_VALUE, "remove deactivates and resets");
	drmtest_check(cpufreq_cpu_get(0) == NULL, "without a cpufreq driver there is no policy (Linux answer)");
}

void test_workers(void)
{
	test_kthread_worker();
	test_rcu_work();
	test_qos_and_cpufreq();
}
