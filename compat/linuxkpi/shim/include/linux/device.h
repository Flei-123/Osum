/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_DEVICE_H
#define LKPI_LINUX_DEVICE_H
#include <linux/kobject.h>
#include <linux/ioport.h>
#include <linux/list.h>
#include <linux/workqueue.h>
#include <linux/kernel.h>
#include <linux/lockdep.h>
#include <linux/atomic.h>
#include <linux/dma-direction.h>
#include <linux/refcount.h>
#include <linux/module.h>
#include <linux/seq_file.h>
#include <linux/sysfs.h>
#include <linux/ratelimit.h>
struct device;
typedef int (*device_match_t)(struct device *dev, const void *data);
struct dev_pm_ops {
	int (*prepare)(struct device *dev);
	void (*complete)(struct device *dev);
	int (*suspend)(struct device *dev);
	int (*resume)(struct device *dev);
	int (*freeze)(struct device *dev);
	int (*thaw)(struct device *dev);
	int (*poweroff)(struct device *dev);
	int (*restore)(struct device *dev);
	int (*suspend_late)(struct device *dev);
	int (*resume_early)(struct device *dev);
	int (*freeze_late)(struct device *dev);
	int (*thaw_early)(struct device *dev);
	int (*poweroff_late)(struct device *dev);
	int (*restore_early)(struct device *dev);
	int (*suspend_noirq)(struct device *dev);
	int (*resume_noirq)(struct device *dev);
	int (*freeze_noirq)(struct device *dev);
	int (*thaw_noirq)(struct device *dev);
	int (*poweroff_noirq)(struct device *dev);
	int (*restore_noirq)(struct device *dev);
	int (*runtime_suspend)(struct device *dev);
	int (*runtime_resume)(struct device *dev);
	int (*runtime_idle)(struct device *dev);
};
#define SET_SYSTEM_SLEEP_PM_OPS(suspend_fn, resume_fn)
#define SIMPLE_DEV_PM_OPS(name, suspend_fn, resume_fn) const struct dev_pm_ops name = { 0 }
#define DEFINE_SIMPLE_DEV_PM_OPS(name, suspend_fn, resume_fn) const struct dev_pm_ops name = { 0 }
#define pm_sleep_ptr(p) (p)
struct of_device_id;
struct device_node;
struct fwnode_handle;
struct kobj_uevent_env;
struct device_driver {
	const char *name;
	const struct attribute_group **dev_groups;
	const struct bus_type *bus;
	struct module *owner;
	const struct dev_pm_ops *pm;
	const struct of_device_id *of_match_table;
	int (*probe)(struct device *dev);
	void (*remove)(struct device *dev);
	void (*shutdown)(struct device *dev);
};
struct bus_type {
	const char *name;
	const char *dev_name;
	int (*match)(struct device *dev, const struct device_driver *drv);
	int (*uevent)(const struct device *dev, struct kobj_uevent_env *env);
	int (*probe)(struct device *dev);
	void (*remove)(struct device *dev);
	void (*shutdown)(struct device *dev);
	const struct dev_pm_ops *pm;
};
struct dev_pm_domain {
	struct dev_pm_ops ops;
	int (*start)(struct device *dev);
	void (*detach)(struct device *dev, bool power_off);
	int (*activate)(struct device *dev);
	void (*sync)(struct device *dev);
	void (*dismiss)(struct device *dev);
};
struct device_type {
	const char *name;
	const struct attribute_group **groups;
	int (*uevent)(const struct device *dev, struct kobj_uevent_env *env);
	void (*release)(struct device *dev);
};
struct class {
	const char *name;
	const struct attribute_group **dev_groups;
	void (*dev_release)(struct device *dev);
	char *(*devnode)(const struct device *dev, umode_t *mode);
};
struct class_attribute {
	struct attribute attr;
	ssize_t (*show)(const struct class *cls, const struct class_attribute *attr, char *buf);
	ssize_t (*store)(const struct class *cls, const struct class_attribute *attr, const char *buf, size_t count);
};
struct class_attribute_string { struct class_attribute attr; char *str; };
#define CLASS_ATTR_STRING(_name, _mode, _str) struct class_attribute_string class_attr_##_name = { { .attr = { .name = #_name, .mode = _mode } }, _str }
static inline int class_create_file(const struct class *cls, const struct class_attribute *attr) { (void)cls; (void)attr; return 0; }
static inline void class_remove_file(const struct class *cls, const struct class_attribute *attr) { (void)cls; (void)attr; }
struct iommu_group;
struct dev_pm_info {
	atomic_t usage_count;
	unsigned int disable_depth:3;
	bool is_suspended:1;
	bool is_prepared:1;
	bool can_wakeup:1;
	bool wakeup_path:1;
	u32 driver_flags;
};
struct device {
	struct kobject kobj;
	struct dev_pm_info power;
	struct dev_pm_domain *pm_domain;
	struct iommu_group *iommu_group;
	const struct bus_type *bus;
	void *driver_data;
	void *platform_data;
	struct device *parent;
	const char *init_name;
	struct device_node *of_node;
	struct device_driver *driver;
	dev_t devt;
	struct fwnode_handle *fwnode;
	const struct device_type *type;
	const struct class *class;
	const struct attribute_group **groups;
	void (*release)(struct device *dev);
};
struct device_attribute {
	struct attribute attr;
	ssize_t (*show)(struct device *dev, struct device_attribute *attr, char *buf);
	ssize_t (*store)(struct device *dev, struct device_attribute *attr, const char *buf, size_t count);
};
#define DEVICE_ATTR(_name, _mode, _show, _store) struct device_attribute dev_attr_##_name = __ATTR(_name, _mode, _show, _store)
#define DEVICE_ATTR_RO(_name) struct device_attribute dev_attr_##_name = __ATTR_RO(_name)
#define DEVICE_ATTR_RW(_name) struct device_attribute dev_attr_##_name = __ATTR_RW(_name)
#define DEVICE_ATTR_WO(_name) struct device_attribute dev_attr_##_name = __ATTR_WO(_name)
#define DL_FLAG_STATELESS (1 << 0)
#define DL_FLAG_AUTOREMOVE_CONSUMER (1 << 1)
#define DL_FLAG_PM_RUNTIME (1 << 2)
#define DL_FLAG_RPM_ACTIVE (1 << 3)
#define DL_FLAG_AUTOREMOVE_SUPPLIER (1 << 4)
struct device_link;
struct device_link *device_link_add(struct device *consumer, struct device *supplier, u32 flags);
void device_link_del(struct device_link *link);
void device_link_remove(void *consumer, struct device *supplier);
void *dev_get_platdata(const struct device *dev);
bool dev_is_pci(const struct device *dev);
bool device_iommu_mapped(struct device *dev);
void device_set_node(struct device *dev, struct fwnode_handle *fwnode);
int dev_set_name(struct device *dev, const char *fmt, ...) __printf(2, 3);
int devm_add_action_or_reset(struct device *dev, void (*action)(void *), void *data);
void device_initialize(struct device *dev);
int device_add(struct device *dev);
void device_del(struct device *dev);
int device_register(struct device *dev);
void device_unregister(struct device *dev);
struct device *device_create(const struct class *cls, struct device *parent, dev_t devt, void *drvdata, const char *fmt, ...) __printf(5, 6);
void device_destroy(const struct class *cls, dev_t devt);
int device_for_each_child(struct device *parent, void *data, int (*fn)(struct device *dev, void *data));
int device_for_each_child_reverse(struct device *parent, void *data, int (*fn)(struct device *dev, void *data));
int device_create_bin_file(struct device *dev, const struct bin_attribute *attr);
void device_remove_bin_file(struct device *dev, const struct bin_attribute *attr);
struct class *class_create(const char *name);
void class_destroy(const struct class *cls);
int bus_register(const struct bus_type *bus);
void bus_unregister(const struct bus_type *bus);
int driver_register(struct device_driver *drv);
void driver_unregister(struct device_driver *drv);
int dev_pm_domain_attach(struct device *dev, bool power_on);
void dev_pm_domain_detach(struct device *dev, bool power_off);
int add_uevent_var(struct kobj_uevent_env *env, const char *format, ...) __printf(2, 3);
const char *dev_name(const struct device *dev);
static inline bool device_is_registered(const struct device *dev) { return dev->kobj.state_in_sysfs; }
struct device *get_device(struct device *dev);
void put_device(struct device *dev);
void device_release_driver(struct device *dev);
int device_reprobe(struct device *dev);
void *devm_kzalloc(struct device *dev, size_t size, gfp_t gfp);
static inline void *devm_kmalloc(struct device *dev, size_t size, gfp_t gfp) { return devm_kzalloc(dev, size, gfp); }
char *devm_kasprintf(struct device *dev, gfp_t gfp, const char *fmt, ...) __printf(3, 4);
void *dev_get_drvdata(const struct device *dev);
void dev_set_drvdata(struct device *dev, void *data);
void dev_printk(const char *level, const struct device *dev, const char *fmt, ...) __printf(3, 4);
const char *dev_driver_string(const struct device *dev);
/* Integrated parts only: nothing here sits behind a removable link (Thunderbolt), and there is one memory node. */
static inline bool dev_is_removable(struct device *dev) { (void)dev; return false; }
static inline int dev_to_node(struct device *dev) { (void)dev; return -1; }
#define dev_WARN(dev, format, ...) WARN(1, "%s %s: " format, dev_driver_string(dev), dev_name(dev), ##__VA_ARGS__)
int device_create_file(struct device *dev, const struct device_attribute *attr);
void device_remove_file(struct device *dev, const struct device_attribute *attr);
int devm_device_add_group(struct device *dev, const struct attribute_group *grp);
#define dev_err(dev, fmt, ...) _printk("lkpi: " fmt, ##__VA_ARGS__)
#define dev_crit(dev, fmt, ...) _printk("lkpi: " fmt, ##__VA_ARGS__)
#define dev_warn(dev, fmt, ...) _printk("lkpi: " fmt, ##__VA_ARGS__)
#define dev_info(dev, fmt, ...) _printk("lkpi: " fmt, ##__VA_ARGS__)
#define dev_info_once(dev, fmt, ...) dev_info(dev, fmt, ##__VA_ARGS__)
#define dev_notice(dev, fmt, ...) _printk("lkpi: " fmt, ##__VA_ARGS__)
#define dev_notice_ratelimited(dev, fmt, ...) dev_notice(dev, fmt, ##__VA_ARGS__)
int dev_err_probe(const struct device *dev, int err, const char *fmt, ...) __printf(3, 4);
#define dev_warn_once(dev, fmt, ...) dev_warn(dev, fmt, ##__VA_ARGS__)
#define kobj_to_dev(k) container_of(k, struct device, kobj)
#define dev_dbg(dev, fmt, ...) no_printk(fmt, ##__VA_ARGS__)
#define dev_emerg(dev, fmt, ...) _printk("lkpi: " fmt, ##__VA_ARGS__)
#define dev_err_once(dev, fmt, ...) dev_err(dev, fmt, ##__VA_ARGS__)
#define dev_err_ratelimited(dev, fmt, ...) dev_err(dev, fmt, ##__VA_ARGS__)
#define dev_dbg_ratelimited(dev, fmt, ...) dev_dbg(dev, fmt, ##__VA_ARGS__)
#define dev_dbg_once(dev, fmt, ...) dev_dbg(dev, fmt, ##__VA_ARGS__)
#define dev_WARN_ONCE(dev, condition, format, ...) \
	WARN_ONCE(condition, "%s %s: " format, dev_driver_string(dev), dev_name(dev), ##__VA_ARGS__)
/* Bus notifier events (include/linux/device/bus.h). */
#define BUS_NOTIFY_ADD_DEVICE 0x00000001
#define BUS_NOTIFY_DEL_DEVICE 0x00000002
#define BUS_NOTIFY_REMOVED_DEVICE 0x00000003
#define BUS_NOTIFY_BIND_DRIVER 0x00000004
#define BUS_NOTIFY_BOUND_DRIVER 0x00000005
#define BUS_NOTIFY_UNBIND_DRIVER 0x00000006
#define BUS_NOTIFY_UNBOUND_DRIVER 0x00000007
#define BUS_NOTIFY_DRIVER_NOT_BOUND 0x00000008
struct notifier_block;
int bus_register_notifier(const struct bus_type *bus, struct notifier_block *nb);
int bus_unregister_notifier(const struct bus_type *bus, struct notifier_block *nb);
#include <linux/of.h>
static inline struct device *bus_find_device_by_of_node(const struct bus_type *bus, const struct device_node *np) { (void)bus; (void)np; return NULL; }
#include <linux/pm.h>
#define module_driver(__driver, __register, __unregister, ...) \
static int __driver##_init(void) { return __register(&(__driver), ##__VA_ARGS__); } \
module_init(__driver##_init); \
static void __driver##_exit(void) { __unregister(&(__driver), ##__VA_ARGS__); } \
module_exit(__driver##_exit)
#endif
