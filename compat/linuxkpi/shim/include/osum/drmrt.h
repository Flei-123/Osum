/* SPDX-License-Identifier: GPL-2.0-only */
/* Hooks of the DRM runtime (shim/drmrt): the places where the serialized shim needs the host or the module to act. */
#ifndef OSUM_DRMRT_H
#define OSUM_DRMRT_H

/* Runs every queued call_rcu() callback now (grace periods end when the module is idle). */
void lkpi_rcu_flush(void);

/* Creates radix_tree_node_cachep once so lib/xarray.c and lib/idr.c can allocate tree nodes. */
int lkpi_xarray_init(void);

/* Makes the first registered KMS device the kernel's display (kms_client.c). -ENODEV when no driver registered one. */
int lkpi_kms_client_attach(void);

/* Lets the first registered render device serve /dev/dri (file_ops.c). -ENODEV without one, -EBUSY when the kernel refuses
 * (the generic core has a driver backend, or another module serves the nodes). */
int lkpi_drm_files_attach(void);
void lkpi_drm_files_detach(void);

/* Fills intel_graphics_stolen_res for an Intel VGA function; does nothing for any other (intel_stolen.c). */
void lkpi_intel_stolen_reserve(void);
/* Tells i915 that the CPU keeps writing to the scanned-out `gem` (intel_frontbuffer.c); does nothing for other drivers. */
struct drm_client_dev;
struct drm_gem_object;
int lkpi_intel_front_writes(struct drm_client_dev *client, struct drm_gem_object *gem);

#endif
