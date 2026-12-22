#ifndef LKPI_LINUX_MODULE_H
#define LKPI_LINUX_MODULE_H

#include <linux/errno.h>
#include <linux/kernel.h>
#include <linux/mutex.h>
#include <linux/init.h>

struct module;
#define THIS_MODULE ((struct module *)0)
#define try_module_get(m) ((void)(m), 1)
static inline void module_put(struct module *m) { (void)m; }
#define request_module_nowait(fmt, ...) 0
/* As in a Linux without CONFIG_MODULES: nothing loads a module on request. */
#define request_module(fmt, ...) (-ENOSYS)
/* No dynamic cross-module symbol lookup (CONFIG_MODULES=n): optional hooks like Intel IPS are absent. */
#define symbol_get(x) NULL
#define symbol_put(x) do { } while (0)

#define LKPI_NOOP_DECL _Static_assert(1, "module metadata")
#define module_param(name, type, perm) LKPI_NOOP_DECL
#define module_param_named(name, var, type, perm) LKPI_NOOP_DECL
#define module_param_unsafe(name, type, perm) LKPI_NOOP_DECL
#define module_param_named_unsafe(name, var, type, perm) LKPI_NOOP_DECL
#define module_param_string(name, string, len, perm) LKPI_NOOP_DECL
#define module_param_array(name, type, nump, perm) LKPI_NOOP_DECL
#define MODULE_PARM_DESC(name, desc) LKPI_NOOP_DECL
#define MODULE_DEVICE_TABLE(bus, table) LKPI_NOOP_DECL
#define MODULE_AUTHOR(text) LKPI_NOOP_DECL
#define MODULE_DESCRIPTION(text) LKPI_NOOP_DECL
#define MODULE_LICENSE(text) LKPI_NOOP_DECL
#define MODULE_FIRMWARE(name) LKPI_NOOP_DECL
#define MODULE_VERSION(v) LKPI_NOOP_DECL
#define MODULE_ALIAS(a) LKPI_NOOP_DECL
#define MODULE_IMPORT_NS(n) LKPI_NOOP_DECL

/* A module set that links several Linux modules: each init becomes a symbol its driver main calls in the Linux order (init.h has the initcalls). */
#ifdef LKPI_MULTI_INIT
#define module_init(fn) extern int lkpi_init_##fn(void) __attribute__((alias(#fn)))
#define module_exit(fn) extern void lkpi_exit_##fn(void) __attribute__((alias(#fn)))
#else
#define module_init(fn) extern int lkpi_driver_init(void) __attribute__((alias(#fn)))
#define module_exit(fn) extern void lkpi_driver_exit(void) __attribute__((alias(#fn)))
#endif

struct kernel_param;
struct kernel_param_ops {
	unsigned int flags;
	int (*set)(const char *val, const struct kernel_param *kp);
	int (*get)(char *buffer, const struct kernel_param *kp);
	void (*free)(void *arg);
};
#define module_param_cb(name, ops, arg, perm) LKPI_NOOP_DECL
#define module_param_cb_unsafe(name, ops, arg, perm) LKPI_NOOP_DECL
#include <linux/sysctl.h>
#endif
