// SPDX-License-Identifier: GPL-2.0-only
// Tests for drm_mode_obj.c, drm_vblank.c, drm_syncobj.c and drm_core_rt.c.
#include <linux/fs.h>
#include <drm/drm_crtc.h>
#include <drm/drm_device.h>
#include <drm/drm_drv.h>
#include <drm/drm_file.h>
#include <drm/drm_mode_config.h>
#include <drm/drm_mode_object.h>
#include <drm/drm_property.h>
#include <drm/drm_syncobj.h>
#include <drm/drm_vblank.h>
#include <linux/dma-fence.h>
#include <linux/idr.h>
#include <linux/slab.h>
#include "drmtest.h"

extern int __drm_mode_object_add(struct drm_device *dev, struct drm_mode_object *obj,
				 uint32_t obj_type, bool register_obj, void (*obj_free_cb)(struct kref *kref));
extern void drm_mode_object_unregister(struct drm_device *dev, struct drm_mode_object *object);
extern struct drm_property *drm_mode_obj_find_prop_id(struct drm_mode_object *obj, uint32_t prop_id);


static int free_cb_hits;
static void mode_obj_free_cb(struct kref *kref)
{
	(void)kref;
	free_cb_hits++;
}

static int vbl_enable_hits;
static int vbl_disable_hits;

static int test_enable_vblank(struct drm_crtc *crtc)
{
	(void)crtc;
	vbl_enable_hits++;
	return 0;
}

static void test_disable_vblank(struct drm_crtc *crtc)
{
	(void)crtc;
	vbl_disable_hits++;
}

static const struct drm_crtc_funcs test_crtc_funcs = {
	.enable_vblank = test_enable_vblank,
	.disable_vblank = test_disable_vblank,
};

struct wrap_dev {
	int magic;
	struct drm_device drm;
};

static const struct drm_driver test_drm_drv = {
	.name = "test-drm",
};

void test_drmcore(void)
{
	struct wrap_dev *w = __devm_drm_dev_alloc(NULL, &test_drm_drv, sizeof(*w), offsetof(struct wrap_dev, drm));
	struct drm_device *dev;
	struct drm_mode_object obj = { 0 };
	struct drm_object_properties props = { 0 };
	struct drm_property prop = { 0 };
	struct drm_mode_object *found;
	uint64_t val = 0;
	struct drm_crtc crtc = { 0 };
	struct drm_file fpriv = { 0 };
	struct drm_pending_vblank_event ev = { 0 };
	struct drm_syncobj *so = NULL, *so2;
	int handle;

	drmtest_check(!IS_ERR(w) && w->drm.driver == &test_drm_drv, "__devm_drm_dev_alloc initializes embedded drm_device");
	dev = &w->drm;

	/* Mode object + property registry */
	free_cb_hits = 0;
	obj.properties = &props;
	drmtest_check(__drm_mode_object_add(dev, &obj, DRM_MODE_OBJECT_CRTC, true, mode_obj_free_cb) == 0 && obj.id >= 1,
		      "__drm_mode_object_add assigns id in object_idr");
	found = drm_mode_object_find(dev, NULL, obj.id, DRM_MODE_OBJECT_CRTC);
	drmtest_check(found == &obj, "drm_mode_object_find resolves object and takes ref");
	drmtest_check(drm_mode_object_find(dev, NULL, obj.id, DRM_MODE_OBJECT_PLANE) == NULL,
		      "drm_mode_object_find rejects wrong object type");
	prop.base.id = 77;
	drm_object_attach_property(&obj, &prop, 11);
	drmtest_check(drm_mode_obj_find_prop_id(&obj, 77) == &prop, "drm_mode_obj_find_prop_id finds attached property");
	drmtest_check(drm_object_property_get_default_value(&obj, &prop, &val) == 0 && val == 11, "property initial value readable");
	drmtest_check(drm_object_property_set_value(&obj, &prop, 99) == 0, "drm_object_property_set_value updates value");
	drmtest_check(drm_object_property_get_default_value(&obj, &prop, &val) == 0 && val == 99, "updated property value persisted");
	drm_mode_object_unregister(dev, &obj);
	drm_mode_object_put(found);
	drmtest_check(free_cb_hits == 0, "object stays alive while initial ref remains");
	drm_mode_object_put(&obj);
	drmtest_check(free_cb_hits == 1, "last drm_mode_object_put runs free_cb");

	/* Vblank state machine + event delivery */
	vbl_enable_hits = vbl_disable_hits = 0;
	drmtest_check(drm_vblank_init(dev, 2) == 0 && drm_dev_has_vblank(dev), "drm_vblank_init allocates 2 pipes");
	crtc.dev = dev;
	crtc.index = 0;
	crtc.funcs = &test_crtc_funcs;
	list_add_tail(&crtc.head, &dev->mode_config.crtc_list);
	INIT_LIST_HEAD(&fpriv.event_list);
	drmtest_check(drm_crtc_vblank_get(&crtc) == -EINVAL, "vblank_get fails while crtc is in modeset");
	drm_crtc_vblank_on(&crtc);
	drmtest_check(drm_crtc_vblank_get(&crtc) == 0, "vblank_get succeeds after vblank_on");
	ev.base.file_priv = &fpriv;
	drm_crtc_arm_vblank_event(&crtc, &ev);
	drmtest_check(drm_crtc_handle_vblank(&crtc) && drm_crtc_vblank_count(&crtc) == 1, "drm_crtc_handle_vblank increments count");
	drmtest_check(!list_empty(&fpriv.event_list) && ev.sequence == 1, "armed vblank event delivered to file event_list");
	drm_crtc_vblank_put(&crtc);
	drm_crtc_vblank_off(&crtc);
	drmtest_check(vbl_disable_hits == 1, "vblank_off invokes crtc->funcs->disable_vblank");

	/* Syncobj */
	idr_init(&fpriv.syncobj_idr);
	drmtest_check(drm_syncobj_create(&so, DRM_SYNCOBJ_CREATE_SIGNALED, NULL) == 0 && so != NULL,
		      "drm_syncobj_create(SIGNALED) attaches signaled stub fence");
	drmtest_check(drm_syncobj_fence_get(so) != NULL, "signaled syncobj carries a fence");
	handle = idr_alloc(&fpriv.syncobj_idr, so, 1, 0, GFP_KERNEL);
	so2 = drm_syncobj_find(&fpriv, (u32)handle);
	drmtest_check(so2 == so, "drm_syncobj_find resolves handle and takes ref");
	drm_syncobj_put(so2);
	idr_remove(&fpriv.syncobj_idr, handle);
	drm_syncobj_put(so);
	idr_destroy(&fpriv.syncobj_idr);

	drm_mode_config_cleanup(dev);
	kfree(dev->vblank);
	kfree(w);
}
