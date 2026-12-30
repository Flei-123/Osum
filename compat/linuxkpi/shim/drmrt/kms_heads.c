// SPDX-License-Identifier: GPL-2.0-only
// Every output besides the kernel's screen: which connector is the screen, buffers for the others, and the log lines.
#include <drm/drm_client.h>
#include <drm/drm_connector.h>
#include <drm/drm_device.h>
#include <drm/drm_edid.h>
#include <drm/drm_fourcc.h>
#include <drm/drm_framebuffer.h>
#include <drm/drm_modes.h>
#include <linux/printk.h>
#include <osum/drmrt.h>
#include <osum/kmsheads.h>

#define EDID_NAME_MAX 14

static bool lit(const struct drm_mode_set *set)
{
	return set->mode && set->num_connectors;
}

static bool built_in(const struct drm_connector *connector)
{
	return connector->connector_type == DRM_MODE_CONNECTOR_eDP || connector->connector_type == DRM_MODE_CONNECTOR_LVDS ||
	       connector->connector_type == DRM_MODE_CONNECTOR_DSI;
}

struct drm_mode_set *lkpi_kms_primary(struct drm_client_dev *client)
{
	struct drm_mode_set *set, *first = NULL;

	for (set = client->modesets; set->crtc; set++) {
		if (!lit(set))
			continue;
		if (built_in(set->connectors[0]))
			return set;
		if (!first)
			first = set;
	}
	return first;
}

unsigned long lkpi_kms_connected(struct drm_device *dev)
{
	struct drm_connector_list_iter iter;
	struct drm_connector *connector;
	unsigned long mask = 0;

	drm_connector_list_iter_begin(dev, &iter);
	drm_for_each_connector_iter(connector, &iter) {
		if (connector->status == connector_status_connected && connector->index < BITS_PER_LONG)
			mask |= 1UL << connector->index;
	}
	drm_connector_list_iter_end(&iter);
	return mask;
}

/* What drm_client_modeset_release does to one modeset. */
static void switch_off(struct drm_client_dev *client, struct drm_mode_set *set)
{
	unsigned int i;

	for (i = 0; i < set->num_connectors; i++) {
		drm_connector_put(set->connectors[i]);
		set->connectors[i] = NULL;
	}
	set->num_connectors = 0;
	drm_mode_destroy(client->dev, set->mode);
	set->mode = NULL;
	set->fb = NULL;
}

void lkpi_kms_heads_fill(struct drm_client_dev *client, struct lkpi_kms_heads *heads, const struct drm_mode_set *primary)
{
	struct drm_mode_set *set;
	unsigned int used = 0;

	for (set = client->modesets; set->crtc; set++) {
		if (set == primary || !lit(set))
			continue;
		if (used < LKPI_KMS_EXTRA_HEADS && !lkpi_kms_buffer_create(client, &heads->extra[used], set->mode->hdisplay,
									    set->mode->vdisplay, DRM_FORMAT_XRGB8888))
			set->fb = heads->extra[used++].client_buffer->fb;
		else
			switch_off(client, set);
	}
}

void lkpi_kms_heads_paint(struct drm_client_dev *client, struct lkpi_kms_heads *heads)
{
	unsigned int i;

	for (i = 0; i < LKPI_KMS_EXTRA_HEADS; i++) {
		struct lkpi_kms_buffer *buffer = &heads->extra[i];
		struct drm_framebuffer *fb;

		if (!buffer->client_buffer)
			continue;
		fb = buffer->client_buffer->fb;
		if (lkpi_kms_buffer_map(client, buffer) || lkpi_intel_front_writes(client, buffer->client_buffer->gem)) {
			_printk("lkpi: external output stays black, its buffer cannot be mapped\n");
			continue;
		}
		lkpi_kms_paint_card(buffer->base, fb->pitches[0], fb->width, fb->height);
	}
}

void lkpi_kms_heads_destroy(struct lkpi_kms_heads *heads)
{
	unsigned int i;

	for (i = 0; i < LKPI_KMS_EXTRA_HEADS; i++) {
		lkpi_kms_buffer_destroy(&heads->extra[i]);
		memset(&heads->extra[i], 0, sizeof(heads->extra[i]));
	}
}

void lkpi_kms_heads_darken(struct drm_client_dev *client, struct lkpi_kms_heads *heads, const struct drm_mode_set *primary)
{
	struct drm_mode_set *set;

	for (set = client->modesets; set->crtc; set++) {
		if (set != primary && lit(set))
			switch_off(client, set);
	}
	lkpi_kms_heads_destroy(heads);
}

static const struct drm_mode_set *modeset_of(struct drm_client_dev *client, const struct drm_connector *connector)
{
	const struct drm_mode_set *set;
	unsigned int i;

	for (set = client->modesets; set->crtc; set++) {
		for (i = 0; set->mode && i < set->num_connectors; i++) {
			if (set->connectors[i] == connector)
				return set;
		}
	}
	return NULL;
}

static void report_one(struct drm_client_dev *client, const struct drm_connector *connector)
{
	const struct drm_mode_set *set = modeset_of(client, connector);
	char name[EDID_NAME_MAX] = "";

	if (connector->status != connector_status_connected) {
		_printk("lkpi: connector %s disconnected\n", connector->name);
		return;
	}
	if (connector->edid_blob_ptr)
		drm_edid_get_monitor_name((const struct edid *)connector->edid_blob_ptr->data, name, sizeof(name));
	if (set)
		_printk("lkpi: connector %s connected, edid \"%s\", mode %ux%u\n", connector->name, name, set->mode->hdisplay,
			set->mode->vdisplay);
	else
		_printk("lkpi: connector %s connected, edid \"%s\", no picture: %s\n", connector->name, name,
			list_empty(&connector->modes) ? "no usable mode" : "no CRTC or mode set refused");
}

void lkpi_kms_report(struct drm_client_dev *client)
{
	struct drm_connector_list_iter iter;
	struct drm_connector *connector;

	drm_connector_list_iter_begin(client->dev, &iter);
	drm_for_each_connector_iter(connector, &iter)
		report_one(client, connector);
	drm_connector_list_iter_end(&iter);
}
