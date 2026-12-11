/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_LOCKDEP_TYPES_H
#define LKPI_LINUX_LOCKDEP_TYPES_H
/* Leaf header (mutex.h and ww_mutex.h need the key type before lockdep.h, which includes mutex.h). Lock validation is off in the shim. */
struct lock_class_key { int unused; };
struct lockdep_map { int unused; };
#define STATIC_LOCKDEP_MAP_INIT(n, k) { 0 }
#define lockdep_init_map(m, n, k, s) do { } while (0)
#define lock_map_acquire(m) do { } while (0)
#define lock_map_release(m) do { } while (0)
#define lock_map_acquire_read(m) do { } while (0)
#define lock_map_acquire_try(m) do { } while (0)
#define LD_WAIT_CONFIG 0
#define DEFINE_WAIT_OVERRIDE_MAP(_name, _wait_type) struct lockdep_map _name = { 0 }
#define mutex_acquire(l, s, t, i) do { } while (0)
#define mutex_release(l, i) do { } while (0)
/* Without CONFIG_LOCKDEP the pin cookie is an empty token. */
struct pin_cookie { };
#define NIL_COOKIE (struct pin_cookie){ }
#define lockdep_pin_lock(l) ({ struct pin_cookie cookie = { }; (void)(l); cookie; })
#define lockdep_repin_lock(l, c) do { (void)(l); (void)(c); } while (0)
#define lockdep_unpin_lock(l, c) do { (void)(l); (void)(c); } while (0)
#endif
