/* SPDX-License-Identifier: GPL-2.0-only */
/* The connectors of the kernel's KMS client (shim/drmrt/kms_heads.c, kms_mirror.c, kms_card.c). The kernel paints one head;
 * every further output mirrors it, and keeps a test card of its own where the hardware cannot. */
#ifndef OSUM_KMSHEADS_H
#define OSUM_KMSHEADS_H
#include <linux/types.h>
#include <osum/kmsbuffer.h>
struct drm_client_dev;
struct drm_device;
struct drm_framebuffer;
struct drm_mode_set;
#define LKPI_KMS_EXTRA_HEADS 3
struct lkpi_kms_heads {
	struct lkpi_kms_buffer extra[LKPI_KMS_EXTRA_HEADS];
};
void lkpi_kms_paint_card(u8 *base, u32 pitch, u32 width, u32 height);
/* One bit per connected connector; differs exactly when something was plugged or unplugged. */
unsigned long lkpi_kms_connected(struct drm_device *dev);
/* The lit modeset the kernel's screen goes to: the built-in panel when there is one. NULL = nothing lit. */
struct drm_mode_set *lkpi_kms_primary(struct drm_client_dev *client);
/* Before the commit: a buffer for every other lit modeset; one without a buffer is switched off, never left without one. */
void lkpi_kms_heads_fill(struct drm_client_dev *client, struct lkpi_kms_heads *heads, const struct drm_mode_set *primary);
/* After the commit. */
void lkpi_kms_heads_paint(struct drm_client_dev *client, struct lkpi_kms_heads *heads);
/* Switches every output but `primary` off and frees the buffers, for a commit the hardware refused. */
void lkpi_kms_heads_darken(struct drm_client_dev *client, struct lkpi_kms_heads *heads, const struct drm_mode_set *primary);
void lkpi_kms_heads_destroy(struct lkpi_kms_heads *heads);
/* Shows `fb`, scaled to each mode, on every lit output besides `primary`; true when at least one does. After the commit. */
bool lkpi_kms_mirror(struct drm_client_dev *client, const struct drm_mode_set *primary, struct drm_framebuffer *fb);
/* One kernel log line per connector: status, EDID name, mode or why there is no picture. */
void lkpi_kms_report(struct drm_client_dev *client);
#endif
