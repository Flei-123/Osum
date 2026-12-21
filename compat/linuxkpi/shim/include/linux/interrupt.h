/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_INTERRUPT_H
#define LKPI_LINUX_INTERRUPT_H
#include <linux/kernel.h>
#include <linux/atomic.h>
#include <linux/cpu.h>
#include <linux/device.h>
#include <linux/workqueue.h>
enum irqreturn { IRQ_NONE = 0, IRQ_HANDLED = 1, IRQ_WAKE_THREAD = 2 };
typedef enum irqreturn irqreturn_t;
typedef irqreturn_t (*irq_handler_t)(int, void *);
#define IRQF_SHARED 0x00000080
#define IRQF_ONESHOT 0x00002000
#define IRQF_NO_SUSPEND 0x00004000
enum { TASKLET_STATE_SCHED, TASKLET_STATE_RUN };
struct tasklet_struct {
	void (*func)(unsigned long);
	unsigned long data;
	int scheduled;
	unsigned long state;
	atomic_t count;
	bool use_callback;
	void (*callback)(struct tasklet_struct *t);
	struct work_struct run; /* queued on system_highpri_wq by drmrt/tasklet.c */
};
#define tasklet_init(t, f, d) do { \
	(t)->func = (f); (t)->data = (d); (t)->scheduled = 0; (t)->state = 0; (t)->use_callback = false; \
	atomic_set(&(t)->count, 0); INIT_LIST_HEAD(&(t)->run.entry); } while (0)
void tasklet_setup(struct tasklet_struct *t, void (*callback)(struct tasklet_struct *));
void tasklet_schedule(struct tasklet_struct *t);
void tasklet_hi_schedule(struct tasklet_struct *t);
void tasklet_kill(struct tasklet_struct *t);
void tasklet_enable(struct tasklet_struct *t);
void tasklet_disable_nosync(struct tasklet_struct *t);
bool tasklet_trylock(struct tasklet_struct *t);
void tasklet_unlock(struct tasklet_struct *t);
void tasklet_unlock_wait(struct tasklet_struct *t);
void tasklet_unlock_spin_wait(struct tasklet_struct *t);
static inline void tasklet_disable(struct tasklet_struct *t) { tasklet_disable_nosync(t); tasklet_unlock_wait(t); }
int request_threaded_irq(unsigned int irq, irq_handler_t handler, irq_handler_t thread_fn, unsigned long flags, const char *name, void *dev);
int request_irq(unsigned int irq, irq_handler_t handler, unsigned long flags, const char *name, void *dev);
void synchronize_hardirq(unsigned int irq);
void free_irq(unsigned int irq, void *dev);
void disable_irq(unsigned int irq);
void enable_irq(unsigned int irq);
void synchronize_irq(unsigned int irq);
void lkpi_irq_set_active(void *dev_id, bool active);
int devm_request_threaded_irq(struct device *dev, unsigned int irq, irq_handler_t handler, irq_handler_t thread_fn, unsigned long flags, const char *name, void *dev_id);
void devm_free_irq(struct device *dev, unsigned int irq, void *dev_id);
int irq_set_affinity_hint(unsigned int irq, const void *mask);
#define from_tasklet(var, callback_tasklet, tasklet_fieldname) container_of(callback_tasklet, __typeof__(*var), tasklet_fieldname)
#endif
