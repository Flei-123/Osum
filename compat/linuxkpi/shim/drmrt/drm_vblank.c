// SPDX-License-Identifier: GPL-2.0-only
// DRM vblank counter, enable/disable refcount, timestamping constants and event delivery (drm_vblank.c equivalent).
#include <drm/drm_crtc.h>
#include <drm/drm_device.h>
#include <drm/drm_drv.h>
#include <drm/drm_file.h>
#include <drm/drm_modes.h>
#include <drm/drm_vblank.h>
#include <linux/ktime.h>
#include <linux/slab.h>

static struct drm_vblank_crtc *vblank_at(struct drm_device *dev, unsigned int pipe)
{
	if (!dev || !dev->vblank || pipe >= dev->num_crtcs)
		return NULL;
	return &dev->vblank[pipe];
}

struct drm_vblank_crtc *drm_crtc_vblank_crtc(struct drm_crtc *crtc)
{
	return crtc ? vblank_at(crtc->dev, (unsigned int)drm_crtc_index(crtc)) : NULL;
}

bool drm_dev_has_vblank(const struct drm_device *dev)
{
	return dev && dev->num_crtcs > 0 && dev->vblank != NULL;
}

int drm_vblank_init(struct drm_device *dev, unsigned int num_crtcs)
{
	unsigned int i;

	if (!dev || !num_crtcs)
		return -EINVAL;
	dev->vblank = kcalloc(num_crtcs, sizeof(*dev->vblank), GFP_KERNEL);
	if (!dev->vblank)
		return -ENOMEM;
	dev->num_crtcs = num_crtcs;
	spin_lock_init(&dev->vbl_lock);
	spin_lock_init(&dev->vblank_time_lock);
	INIT_LIST_HEAD(&dev->vblank_event_list);
	for (i = 0; i < num_crtcs; i++) {
		struct drm_vblank_crtc *v = &dev->vblank[i];

		v->dev = dev;
		v->pipe = i;
		v->inmodeset = 1;
		init_waitqueue_head(&v->queue);
		seqlock_init(&v->seqlock);
		INIT_LIST_HEAD(&v->pending_work);
	}
	return 0;
}

u64 drm_vblank_count(struct drm_device *dev, unsigned int pipe)
{
	struct drm_vblank_crtc *v = vblank_at(dev, pipe);

	return v ? atomic64_read(&v->count) : 0;
}

u64 drm_crtc_vblank_count(struct drm_crtc *crtc)
{
	struct drm_vblank_crtc *v = drm_crtc_vblank_crtc(crtc);

	return v ? atomic64_read(&v->count) : 0;
}

u64 drm_crtc_accurate_vblank_count(struct drm_crtc *crtc)
{
	return drm_crtc_vblank_count(crtc);
}

int drm_vblank_get(struct drm_device *dev, unsigned int pipe)
{
	struct drm_vblank_crtc *v = vblank_at(dev, pipe);
	struct drm_crtc *crtc;

	if (!v)
		return -EINVAL;
	if (!v->enabled && v->inmodeset)
		return -EINVAL;
	if (atomic_inc_return(&v->refcount) == 1 && !v->enabled) {
		crtc = NULL;
		list_for_each_entry(crtc, &dev->mode_config.crtc_list, head) {
			if (crtc->index == pipe)
				break;
		}
		if (crtc && crtc->index != pipe)
			crtc = NULL;
		if (crtc && crtc->funcs && crtc->funcs->enable_vblank) {
			int rc = crtc->funcs->enable_vblank(crtc);

			if (rc) {
				atomic_dec(&v->refcount);
				return rc;
			}
		}
		v->enabled = true;
	}
	return 0;
}

void drm_vblank_put(struct drm_device *dev, unsigned int pipe)
{
	struct drm_vblank_crtc *v = vblank_at(dev, pipe);

	if (!v)
		return;
	if (atomic_read(&v->refcount) > 0)
		atomic_dec(&v->refcount);
}

int drm_crtc_vblank_get(struct drm_crtc *crtc)
{
	return crtc ? drm_vblank_get(crtc->dev, (unsigned int)drm_crtc_index(crtc)) : -EINVAL;
}

void drm_crtc_vblank_put(struct drm_crtc *crtc)
{
	if (crtc)
		drm_vblank_put(crtc->dev, (unsigned int)drm_crtc_index(crtc));
}

void drm_crtc_vblank_on(struct drm_crtc *crtc)
{
	struct drm_vblank_crtc *v = drm_crtc_vblank_crtc(crtc);

	if (!v)
		return;
	v->inmodeset = 0;
	v->enabled = true;
}

void drm_crtc_vblank_off(struct drm_crtc *crtc)
{
	struct drm_vblank_crtc *v = drm_crtc_vblank_crtc(crtc);

	if (!v)
		return;
	if (v->enabled && crtc->funcs && crtc->funcs->disable_vblank)
		crtc->funcs->disable_vblank(crtc);
	v->enabled = false;
	v->inmodeset = 1;
}

void drm_crtc_vblank_reset(struct drm_crtc *crtc)
{
	struct drm_vblank_crtc *v = drm_crtc_vblank_crtc(crtc);

	if (!v)
		return;
	v->enabled = false;
	v->inmodeset = 1;
}

void drm_crtc_vblank_restore(struct drm_crtc *crtc)
{
	struct drm_vblank_crtc *v = drm_crtc_vblank_crtc(crtc);

	if (v)
		v->time = ktime_get();
}

void drm_crtc_set_max_vblank_count(struct drm_crtc *crtc, u32 max_vblank_count)
{
	struct drm_vblank_crtc *v = drm_crtc_vblank_crtc(crtc);

	if (v)
		v->max_vblank_count = max_vblank_count;
}

wait_queue_head_t *drm_crtc_vblank_waitqueue(struct drm_crtc *crtc)
{
	struct drm_vblank_crtc *v = drm_crtc_vblank_crtc(crtc);

	return v ? &v->queue : NULL;
}

int drm_crtc_next_vblank_start(struct drm_crtc *crtc, ktime_t *vblanktime)
{
	struct drm_vblank_crtc *v = drm_crtc_vblank_crtc(crtc);

	if (!v || !v->framedur_ns || !vblanktime)
		return -EINVAL;
	*vblanktime = ktime_add_ns(v->time ? v->time : ktime_get(), v->framedur_ns);
	return 0;
}

void drm_crtc_send_vblank_event(struct drm_crtc *crtc, struct drm_pending_vblank_event *e)
{
	struct drm_vblank_crtc *v;
	u64 seq = 0;
	ktime_t now;

	if (!e)
		return;
	v = crtc ? drm_crtc_vblank_crtc(crtc) : NULL;
	if (v)
		seq = (u64)atomic64_read(&v->count);
	now = ktime_get();
	e->sequence = seq;
	e->event.vbl.sequence = (u32)seq;
	e->event.vbl.tv_sec = (u32)(ktime_to_ns(now) / 1000000000ULL);
	e->event.vbl.tv_usec = (u32)((ktime_to_ns(now) % 1000000000ULL) / 1000ULL);
	if (e->base.file_priv)
		list_add_tail(&e->base.link, &e->base.file_priv->event_list);
}

void drm_crtc_arm_vblank_event(struct drm_crtc *crtc, struct drm_pending_vblank_event *e)
{
	struct drm_vblank_crtc *v = drm_crtc_vblank_crtc(crtc);

	if (!crtc || !e)
		return;
	e->pipe = (unsigned int)drm_crtc_index(crtc);
	e->sequence = (v ? (u64)atomic64_read(&v->count) : 0) + 1;
	list_add_tail(&e->base.link, &crtc->dev->vblank_event_list);
}

bool drm_crtc_handle_vblank(struct drm_crtc *crtc)
{
	struct drm_vblank_crtc *v = drm_crtc_vblank_crtc(crtc);
	struct drm_pending_vblank_event *e, *tmp;
	u64 seq;

	if (!v || !v->enabled)
		return false;
	seq = (u64)atomic64_inc_return(&v->count);
	v->time = ktime_get();
	list_for_each_entry_safe(e, tmp, &crtc->dev->vblank_event_list, base.link) {
		if (e->pipe != v->pipe || e->sequence > seq)
			continue;
		list_del(&e->base.link);
		drm_crtc_send_vblank_event(crtc, e);
	}
	wake_up_all(&v->queue);
	return true;
}

void drm_crtc_wait_one_vblank(struct drm_crtc *crtc)
{
	struct drm_vblank_crtc *v = drm_crtc_vblank_crtc(crtc);

	if (!v)
		return;
	/* Single-stack shim cannot block waiting for a future IRQ: advance count if vblank is active. */
	if (v->enabled)
		drm_crtc_handle_vblank(crtc);
}

void drm_calc_timestamping_constants(struct drm_crtc *crtc, const struct drm_display_mode *mode)
{
	struct drm_vblank_crtc *v = drm_crtc_vblank_crtc(crtc);
	u64 dotclock_hz;

	if (!v || !mode || !mode->crtc_clock)
		return;
	v->hwmode = *mode;
	dotclock_hz = (u64)mode->crtc_clock * 1000ULL;
	v->linedur_ns = (int)(((u64)mode->crtc_htotal * 1000000000ULL) / dotclock_hz);
	v->framedur_ns = v->linedur_ns * mode->crtc_vtotal;
}

bool drm_crtc_vblank_helper_get_vblank_timestamp_internal(struct drm_crtc *crtc, int *max_error,
							  ktime_t *vblank_time, bool in_vblank_irq,
							  drm_vblank_get_scanout_position_func get_scanout_position)
{
	(void)crtc;
	(void)in_vblank_irq;
	(void)get_scanout_position;
	if (max_error)
		*max_error = 0;
	if (vblank_time)
		*vblank_time = ktime_get();
	return true;
}
