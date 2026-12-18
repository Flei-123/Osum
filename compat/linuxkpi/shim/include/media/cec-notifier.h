/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_MEDIA_CEC_NOTIFIER_H
#define LKPI_MEDIA_CEC_NOTIFIER_H
#include <linux/err.h>
#include <media/cec.h>
/* There is no CEC core (CONFIG_CEC_CORE=n, kconfig_drm.h): the stubs of the real header's #else branch. The real header cannot
 * be staged, it pulls in rc-core.h and cdev.h. */
struct cec_notifier;
static inline struct cec_notifier *cec_notifier_conn_register(struct device *hdmi_dev, const char *port_name, const struct cec_connector_info *conn_info)
{
	return (struct cec_notifier *)0xdeadfeed; /* callers expect a non-NULL pointer on success */
}
static inline void cec_notifier_conn_unregister(struct cec_notifier *n) { (void)n; }
static inline void cec_notifier_set_phys_addr(struct cec_notifier *n, u16 pa) { (void)n; (void)pa; }
static inline void cec_notifier_phys_addr_invalidate(struct cec_notifier *n) { (void)n; }
static inline void cec_notifier_set_phys_addr_from_edid(struct cec_notifier *n, const struct edid *edid) { (void)n; (void)edid; }
#endif
