/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PERCPU_H
#define LKPI_LINUX_PERCPU_H
#include <linux/slab.h>
#include <linux/smp.h>
/* One CPU: a per-CPU variable is the variable itself. */
#define DEFINE_PER_CPU(type, name) __typeof__(type) name
#define DECLARE_PER_CPU(type, name) extern __typeof__(type) name
#define this_cpu_ptr(p) (p)
#define per_cpu_ptr(p, cpu) (p)
#define raw_cpu_ptr(p) (p)
#define per_cpu(var, cpu) (var)
#define this_cpu_read(var) (var)
#define this_cpu_write(var, val) ((var) = (val))
#define this_cpu_add(var, val) ((var) += (val))
#define this_cpu_inc(var) ((var)++)
#define this_cpu_dec(var) ((var)--)
#define alloc_percpu(type) ((type *)kzalloc(sizeof(type), GFP_KERNEL))
#define free_percpu(p) kfree(p)
#define get_cpu_ptr(p) (p)
#define put_cpu_ptr(p) do { (void)(p); } while (0)
#endif
