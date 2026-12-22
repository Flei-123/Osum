/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_POLL_H
#define LKPI_LINUX_POLL_H
#include <linux/fs.h>
#include <linux/wait.h>
#include <asm/poll.h>
/* ABI values of uapi/linux/eventpoll.h (x86). */
#define EPOLLIN 0x00000001
#define EPOLLPRI 0x00000002
#define EPOLLOUT 0x00000004
#define EPOLLERR 0x00000008
#define EPOLLHUP 0x00000010
#define EPOLLRDNORM 0x00000040
#define EPOLLRDBAND 0x00000080
#define EPOLLWRNORM 0x00000100
#define EPOLLWRBAND 0x00000200
typedef struct poll_table_struct {
	void (*_qproc)(struct file *, wait_queue_head_t *, struct poll_table_struct *);
	unsigned long _key;
} poll_table;
static inline void poll_wait(struct file *filp, wait_queue_head_t *wait_address, poll_table *p)
{
	if (p && p->_qproc && wait_address)
		p->_qproc(filp, wait_address, p);
}
#define wake_up_interruptible_poll(q, m) wake_up_interruptible(q)
#endif
