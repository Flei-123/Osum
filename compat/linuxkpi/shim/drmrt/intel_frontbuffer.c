// SPDX-License-Identifier: GPL-2.0-only
// i915 shows copies of the scan-out buffer where that saves power: a compressed one (FBC) or the panel's own memory (PSR).
// Both are dropped when the driver is told that the CPU writes to the buffer, and stay off until a flush is reported, which
// never comes while the kernel paints. Linux's fbdev console on i915 holds them off the same way.
#include <drm/drm_client.h>
#include <drm/drm_device.h>
#include <drm/drm_drv.h>
#include <drm/drm_file.h>
#include <drm/drm_gem.h>
#include <drm/drm_ioctl.h>
#include <linux/string.h>
#include <osum/drmrt.h>
#include <uapi/drm/i915_drm.h>

/* The driver's own call for user programs that draw into a front buffer through a write-combined mapping. */
int lkpi_intel_front_writes(struct drm_client_dev *client, struct drm_gem_object *gem)
{
	const struct drm_driver *driver = client->dev->driver;
	struct drm_i915_gem_set_domain domain = {
		.read_domains = I915_GEM_DOMAIN_WC,
		.write_domain = I915_GEM_DOMAIN_WC,
	};
	int ret;

	if (strcmp(driver->name, "i915"))
		return 0;
	ret = drm_gem_handle_create(client->file, gem, &domain.handle);
	if (ret)
		return ret;
	ret = driver->ioctls[DRM_I915_GEM_SET_DOMAIN].func(client->dev, &domain, client->file);
	drm_gem_handle_delete(client->file, domain.handle);
	return ret;
}
