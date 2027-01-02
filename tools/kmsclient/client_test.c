// SPDX-License-Identifier: GPL-2.0-only
// Drives the real kms_client.c through start and hotplug and records every commit and every report of CPU writes: on i915 a
// commit after the last report leaves the built-in panel on its own stale copy.
#include <string.h>
#include "kms_client.c"

static struct drm_device device;
static struct drm_minor minor = { &device };
static struct drm_crtc screen_crtc;
static struct drm_display_mode mode = { 2496, 1664 };
static struct drm_mode_set modesets[2];
static struct drm_framebuffer fb = { { 2496 * 4 } };
static struct drm_gem_object gem;
static struct drm_client_buffer client_buffer = { &fb, &gem };
static struct drm_client_dev *client;
static char pixels[16];
int drm_minors_xa;

static int monitor;		/* an external output is connected */
static int refuse_commits;	/* how many of the next commits fail */
static int commits, reports, stale;	/* stale: a commit happened after the last report */
static int failures;

static void committed(void) { commits++; stale = 1; }

struct drm_minor *drm_minor_acquire(int *xa, unsigned int id) { (void)xa; return id ? NULL : &minor; }
void drm_minor_release(struct drm_minor *m) { (void)m; }
int drm_core_check_feature(const struct drm_device *dev, int feature) { (void)dev; (void)feature; return 1; }
int drm_client_init(struct drm_device *dev, struct drm_client_dev *c, const char *name, const struct drm_client_funcs *funcs)
{
	(void)name;
	c->dev = dev;
	c->funcs = funcs;
	return 0;
}
void drm_client_register(struct drm_client_dev *c) { client = c; }
void drm_client_release(struct drm_client_dev *c) { (void)c; }
int drm_client_modeset_probe(struct drm_client_dev *c, unsigned int w, unsigned int h) { (void)c; (void)w; (void)h; return 0; }
int drm_client_modeset_commit(struct drm_client_dev *c)
{
	(void)c;
	if (refuse_commits) {
		refuse_commits--;
		return -EINVAL;
	}
	committed();
	return 0;
}
unsigned long long k_panel_attach(unsigned long long b, unsigned long long w, unsigned long long h, unsigned long long p)
{
	(void)b; (void)w; (void)h; (void)p;
	return 1;
}
unsigned long long k_panel_detach(void) { return 1; }

int lkpi_kms_buffer_create(struct drm_client_dev *c, struct lkpi_kms_buffer *buf, u32 w, u32 h, u32 format)
{
	(void)c; (void)w; (void)h; (void)format;
	buf->client_buffer = &client_buffer;
	buf->base = (u8 *)pixels;
	return 0;
}
int lkpi_kms_buffer_map(struct drm_client_dev *c, struct lkpi_kms_buffer *buf) { (void)c; (void)buf; return 0; }
void lkpi_kms_buffer_destroy(struct lkpi_kms_buffer *buf) { (void)buf; }
void lkpi_kms_paint_card(u8 *base, u32 pitch, u32 w, u32 h) { (void)base; (void)pitch; (void)w; (void)h; }
struct drm_mode_set *lkpi_kms_primary(struct drm_client_dev *c) { (void)c; return &modesets[0]; }
unsigned long lkpi_kms_connected(struct drm_device *dev) { (void)dev; return monitor ? 3 : 1; }
void lkpi_kms_heads_fill(struct drm_client_dev *c, struct lkpi_kms_heads *h, const struct drm_mode_set *p) { (void)c; (void)h; (void)p; }
void lkpi_kms_heads_paint(struct drm_client_dev *c, struct lkpi_kms_heads *h) { (void)c; (void)h; }
void lkpi_kms_heads_darken(struct drm_client_dev *c, struct lkpi_kms_heads *h, const struct drm_mode_set *p) { (void)c; (void)h; (void)p; }
void lkpi_kms_heads_destroy(struct lkpi_kms_heads *h) { (void)h; }
void lkpi_kms_report(struct drm_client_dev *c) { (void)c; }
bool lkpi_kms_mirror(struct drm_client_dev *c, const struct drm_mode_set *p, struct drm_framebuffer *f)
{
	(void)c; (void)p; (void)f;
	if (monitor)
		committed();
	return monitor;
}
void lkpi_kms_cursor_attach(struct drm_client_dev *c, struct drm_crtc *crtc) { (void)c; (void)crtc; committed(); }
void lkpi_kms_cursor_detach(void) { }
int lkpi_intel_front_writes(struct drm_client_dev *c, struct drm_gem_object *g)
{
	(void)c;
	if (g == &gem) {
		reports++;
		stale = 0;
	}
	return 0;
}

static void expect_reported(const char *flow)
{
	int ok = reports && !stale;

	printf("%s %s: CPU writes reported after the last commit (commits=%d)\n", ok ? "OK" : "FAIL", flow, commits);
	failures += !ok;
	commits = reports = stale = 0;
}

static void start(int with_monitor, int refused, const char *flow)
{
	monitor = with_monitor;
	refuse_commits = refused;
	client = NULL;
	if (lkpi_kms_client_attach() || !client) {
		printf("FAIL %s: the client did not come up\n", flow);
		failures++;
		return;
	}
	expect_reported(flow);
}

static void replug(int with_monitor, int refused, const char *flow)
{
	monitor = with_monitor;
	refuse_commits = refused;
	client->funcs->hotplug(client);
	expect_reported(flow);
}

int main(void)
{
	modesets[0] = (struct drm_mode_set){ &screen_crtc, &mode, NULL };
	start(0, 0, "start");
	replug(1, 0, "plug");
	replug(0, 0, "unplug");
	client->funcs->unregister(client);
	start(1, 0, "start mirrored");
	replug(0, 1, "unplug, first mode set refused");
	replug(1, 2, "plug, every mode set refused");
	client->funcs->unregister(client);
	return failures != 0;
}
