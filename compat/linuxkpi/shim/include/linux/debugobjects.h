/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_DEBUGOBJECTS_H
#define LKPI_LINUX_DEBUGOBJECTS_H
/* CONFIG_DEBUG_OBJECTS=n: the object lifetime hooks vanish. */
#define debug_object_init(addr, descr) do { } while (0)
#define debug_object_activate(addr, descr) (0)
#define debug_object_deactivate(addr, descr) do { } while (0)
#define debug_object_free(addr, descr) do { } while (0)
#endif
