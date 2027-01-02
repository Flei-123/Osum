/* SPDX-License-Identifier: GPL-2.0-only */
/* Just enough of the Linux DRM types for shim/drmrt/kms_client.c to build on the host; run.sh maps every Linux header here. */
#ifndef KMSCLIENT_FAKE_DRM_H
#define KMSCLIENT_FAKE_DRM_H

#include <errno.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef uint8_t u8;
typedef uint32_t u32;
typedef uint64_t u64;

#define GFP_KERNEL 0
#define DRM_FORMAT_XRGB8888 0x34325258u
#define DRIVER_MODESET 1
#define IS_ERR(p) ((p) == NULL)
#define container_of(ptr, type, member) ((type *)((char *)(ptr) - offsetof(type, member)))
#define kzalloc(size, flags) calloc(1, size)
#define kfree(p) free(p)
#define _printk(...) ((void)0)

struct iosys_map { void *vaddr; };
struct drm_gem_object { int unused; };
struct drm_crtc { int unused; };
struct drm_file { int unused; };
struct drm_mode_config { int max_width, max_height; };
struct drm_device { struct drm_mode_config mode_config; };
struct drm_minor { struct drm_device *dev; };
struct drm_display_mode { unsigned int hdisplay, vdisplay; };
struct drm_framebuffer { unsigned int pitches[1]; };
struct drm_client_buffer { struct drm_framebuffer *fb; struct drm_gem_object *gem; };
struct drm_mode_set { struct drm_crtc *crtc; struct drm_display_mode *mode; struct drm_framebuffer *fb; };
struct drm_client_dev;
struct drm_client_funcs {
	void (*unregister)(struct drm_client_dev *client);
	int (*hotplug)(struct drm_client_dev *client);
};
struct drm_client_dev {
	struct drm_device *dev;
	const struct drm_client_funcs *funcs;
};

extern int drm_minors_xa;
struct drm_minor *drm_minor_acquire(int *xa, unsigned int id);
void drm_minor_release(struct drm_minor *minor);
int drm_core_check_feature(const struct drm_device *dev, int feature);
int drm_client_init(struct drm_device *dev, struct drm_client_dev *client, const char *name,
		    const struct drm_client_funcs *funcs);
void drm_client_register(struct drm_client_dev *client);
void drm_client_release(struct drm_client_dev *client);
int drm_client_modeset_probe(struct drm_client_dev *client, unsigned int width, unsigned int height);
int drm_client_modeset_commit(struct drm_client_dev *client);

unsigned long long k_panel_attach(unsigned long long base, unsigned long long width, unsigned long long height,
				  unsigned long long pitch);
unsigned long long k_panel_detach(void);
#endif
