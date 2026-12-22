// SPDX-License-Identifier: GPL-2.0-only
// Firmware registry of the shared runtime: blobs the kernel served (k_fwreq, sha256-pinned) or the module embedded,
// looked up by basename because drivers ask with their Linux path ("amdgpu/renoir_dmcub.bin").
#include "lkpi_common.h"
#include "fw_pins.h"
#include <linux/firmware.h>
#include <linux/workqueue.h>
#include <linux/slab.h>
#include <osum/osum_if.h>

#define LKPI_FRAME_BYTES 4096
#define LKPI_FW_REGISTRY_MAX 8

struct fw_entry {
	const char *name;
	const void *data;
	size_t size;
	unsigned long long frames;
};

struct fw_request {
	struct work_struct work;
	const char *name;
	struct device *dev;
	void *context;
	void (*cont)(const struct firmware *fw, void *context);
};

static struct fw_entry fw_registry[LKPI_FW_REGISTRY_MAX];
static unsigned int fw_count;

int lkpi_firmware_register(const char *name, const void *data, size_t size)
{
	if (fw_count >= LKPI_FW_REGISTRY_MAX)
		return -ENOSPC;
	fw_registry[fw_count].name = name;
	fw_registry[fw_count].data = data;
	fw_registry[fw_count].size = size;
	fw_registry[fw_count].frames = 0;
	fw_count++;
	return 0;
}

int lkpi_firmware_load(const char *name, const unsigned char *hash, size_t cap)
{
	unsigned long long frames = (cap + LKPI_FRAME_BYTES - 1) / LKPI_FRAME_BYTES;
	unsigned long long base = k_frames(frames);
	unsigned long long size;
	int rc;

	if (!base)
		return -ENOMEM;
	size = k_fwreq(name, hash, base, frames * LKPI_FRAME_BYTES);
	if (!size) {
		k_frames_free(base, frames);
		return -ENOENT;
	}
	rc = lkpi_firmware_register(name, (const void *)base, size);
	if (rc) {
		k_frames_free(base, frames);
		return rc;
	}
	fw_registry[fw_count - 1].frames = frames;
	return 0;
}

/* Fails only when the store served nothing: drivers probe several blob versions and live with one. */
int lkpi_firmware_load_pins(const struct lkpi_fw_pin *pins, unsigned int count)
{
	unsigned int i;
	unsigned int loaded = 0;
	int rc = -ENOENT;

	for (i = 0; i < count; i++) {
		int one = lkpi_firmware_load(pins[i].name, pins[i].hash, pins[i].cap);

		if (one)
			rc = one;
		else
			loaded++;
	}
	_printk("lkpi: firmware %u of %u pinned files served\n", loaded, count);
	return loaded ? 0 : rc;
}

void lkpi_firmware_clear(void)
{
	unsigned int i;

	for (i = 0; i < fw_count; i++)
		if (fw_registry[i].frames)
			k_frames_free((unsigned long long)fw_registry[i].data, fw_registry[i].frames);
	fw_count = 0;
}

static const char *firmware_basename(const char *name)
{
	const char *slash = name;

	for (; *name; name++) {
		if (*name == '/')
			slash = name + 1;
	}
	return slash;
}

int firmware_request_nowarn(const struct firmware **fw, const char *name, struct device *dev)
{
	struct firmware *found;
	unsigned int i;

	(void)dev;
	*fw = NULL;
	name = firmware_basename(name);
	for (i = 0; i < fw_count; i++) {
		if (strcmp(fw_registry[i].name, name))
			continue;
		found = kzalloc(sizeof(*found), GFP_KERNEL);
		if (!found)
			return -ENOMEM;
		found->data = fw_registry[i].data;
		found->size = fw_registry[i].size;
		*fw = found;
		return 0;
	}
	return -ENOENT;
}

int request_firmware(const struct firmware **fw, const char *name, struct device *dev)
{
	int rc = firmware_request_nowarn(fw, name, dev);

	if (rc)
		_printk("lkpi: firmware %s not available (%d)\n", name, rc);
	return rc;
}

int request_firmware_direct(const struct firmware **fw, const char *name, struct device *dev)
{
	return firmware_request_nowarn(fw, name, dev);
}

void release_firmware(const struct firmware *fw)
{
	kfree(fw);
}

static void fw_request_run(struct work_struct *work)
{
	struct fw_request *req = container_of(work, struct fw_request, work);
	const struct firmware *fw = NULL;

	request_firmware(&fw, req->name, req->dev);
	req->cont(fw, req->context);
	kfree(req);
}

int request_firmware_nowait(struct module *module, bool uevent, const char *name, struct device *dev, gfp_t gfp,
			    void *context, void (*cont)(const struct firmware *fw, void *context))
{
	struct fw_request *req = kzalloc(sizeof(*req), gfp);

	(void)module;
	(void)uevent;
	if (!req)
		return -ENOMEM;
	INIT_WORK(&req->work, fw_request_run);
	req->name = name;
	req->dev = dev;
	req->context = context;
	req->cont = cont;
	schedule_work(&req->work);
	return 0;
}
