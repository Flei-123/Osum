/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_MEDIA_CEC_H
#define LKPI_MEDIA_CEC_H
#include <linux/types.h>
#include <linux/ktime.h>
#include <linux/cec.h>
/* The adapter API the display helpers drive (struct cec_msg, CEC_* come from the user ABI header of the tree).
 * The CEC core itself is not part of the shim: the functions below are the measured gap. */
#define CEC_CAP_DEFAULTS (CEC_CAP_LOG_ADDRS | CEC_CAP_TRANSMIT | CEC_CAP_PASSTHROUGH | CEC_CAP_RC)
struct device;
struct edid;
struct module;
struct seq_file;
struct drm_connector;
struct cec_adapter;
struct cec_notifier;
struct cec_adap_ops {
	int (*adap_enable)(struct cec_adapter *adap, bool enable);
	int (*adap_monitor_all_enable)(struct cec_adapter *adap, bool enable);
	int (*adap_monitor_pin_enable)(struct cec_adapter *adap, bool enable);
	int (*adap_log_addr)(struct cec_adapter *adap, u8 logical_addr);
	void (*adap_unconfigured)(struct cec_adapter *adap);
	int (*adap_transmit)(struct cec_adapter *adap, u8 attempts, u32 signal_free_time, struct cec_msg *msg);
	void (*adap_status)(struct cec_adapter *adap, struct seq_file *file);
	void (*adap_free)(struct cec_adapter *adap);
	void (*configured)(struct cec_adapter *adap);
	int (*received)(struct cec_adapter *adap, struct cec_msg *msg);
};
struct cec_adapter {
	struct module *owner;
	char name[32];
	const struct cec_adap_ops *ops;
	void *priv;
	u32 capabilities;
	u8 available_log_addrs;
	u16 phys_addr;
	bool is_configured;
	struct cec_log_addrs log_addrs;
	struct cec_connector_info conn_info;
};
static inline void *cec_get_drvdata(const struct cec_adapter *adap) { return adap->priv; }
static inline void cec_fill_conn_info_from_drm(struct cec_connector_info *conn_info, const struct drm_connector *connector)
{
	(void)connector;
	__builtin_memset(conn_info, 0, sizeof(*conn_info));
}
#endif
