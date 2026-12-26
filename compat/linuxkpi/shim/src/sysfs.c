// SPDX-License-Identifier: GPL-2.0-only
// kobject lifetime, sysfs, debugfs and seq_file of the shared runtime. Osum has no sysfs or debugfs tree, so attribute
// files are accepted and never shown, and debugfs creation fails like Linux built without CONFIG_DEBUG_FS. kobjects
// still count references: drivers free the memory around an embedded kobject in its ktype release callback.
#include "lkpi_common.h"
#include <linux/device.h>
#include <linux/sysfs.h>
#include <linux/debugfs.h>
#include <linux/relay.h>
#include <linux/sysctl.h>
#include <linux/seq_file.h>
#include <linux/suspend.h>
#include <linux/slab.h>

#define KOBJECT_NAME_MAX 64

static ssize_t kobj_attr_show(struct kobject *kobj, struct attribute *attr, char *buf)
{
	struct kobj_attribute *kattr = container_of(attr, struct kobj_attribute, attr);

	return kattr->show ? kattr->show(kobj, kattr, buf) : -EIO;
}

static ssize_t kobj_attr_store(struct kobject *kobj, struct attribute *attr, const char *buf, size_t count)
{
	struct kobj_attribute *kattr = container_of(attr, struct kobj_attribute, attr);

	return kattr->store ? kattr->store(kobj, kattr, buf, count) : -EIO;
}

const struct sysfs_ops kobj_sysfs_ops = {
	.show = kobj_attr_show,
	.store = kobj_attr_store,
};

static int kobject_vset_name(struct kobject *kobj, const char *fmt, va_list args)
{
	char name[KOBJECT_NAME_MAX];
	const char *copy;
	int len = vsnprintf(name, sizeof(name), fmt, args);

	if (len < 0 || len >= (int)sizeof(name))
		return -EINVAL;
	copy = kstrdup(name, GFP_KERNEL);
	if (!copy)
		return -ENOMEM;
	kfree(kobj->name);
	kobj->name = copy;
	return 0;
}

int kobject_set_name(struct kobject *kobj, const char *fmt, ...)
{
	va_list args;
	int rc;

	va_start(args, fmt);
	rc = kobject_vset_name(kobj, fmt, args);
	va_end(args);
	return rc;
}

void kobject_init(struct kobject *kobj, const struct kobj_type *ktype)
{
	kref_init(&kobj->kref);
	INIT_LIST_HEAD(&kobj->entry);
	kobj->ktype = ktype;
	kobj->state_initialized = 1;
}

int kobject_add(struct kobject *kobj, struct kobject *parent, const char *fmt, ...)
{
	va_list args;
	int rc;

	va_start(args, fmt);
	rc = kobject_vset_name(kobj, fmt, args);
	va_end(args);
	kobj->parent = parent;
	return rc;
}

int kobject_init_and_add(struct kobject *kobj, const struct kobj_type *ktype, struct kobject *parent, const char *fmt,
			 ...)
{
	va_list args;
	int rc;

	kobject_init(kobj, ktype);
	va_start(args, fmt);
	rc = kobject_vset_name(kobj, fmt, args);
	va_end(args);
	kobj->parent = parent;
	return rc;
}

static void kobject_release(struct kref *kref)
{
	struct kobject *kobj = container_of(kref, struct kobject, kref);
	const char *name = kobj->name;

	// The release callback usually frees the memory holding kobj: read everything needed before calling it.
	if (kobj->ktype && kobj->ktype->release)
		kobj->ktype->release(kobj);
	kfree(name);
}

void kobject_put(struct kobject *kobj)
{
	if (kobj)
		kref_put(&kobj->kref, kobject_release);
}

int kset_register(struct kset *kset)
{
	kobject_init(&kset->kobj, NULL);
	INIT_LIST_HEAD(&kset->list);
	return 0;
}

int kobject_uevent_env(struct kobject *kobj, enum kobject_action action, char *envp[])
{
	(void)kobj;
	(void)action;
	(void)envp;
	return 0;
}

static int sysfs_vemit_at(char *buf, int at, const char *fmt, va_list args)
{
	int len;

	if (!buf || at < 0 || at >= (int)PAGE_SIZE)
		return 0;
	len = vsnprintf(buf + at, PAGE_SIZE - at, fmt, args);
	return len < (int)PAGE_SIZE - at ? len : (int)PAGE_SIZE - at - 1;
}

int sysfs_emit(char *buf, const char *fmt, ...)
{
	va_list args;
	int len;

	va_start(args, fmt);
	len = sysfs_vemit_at(buf, 0, fmt, args);
	va_end(args);
	return len;
}

int sysfs_emit_at(char *buf, int at, const char *fmt, ...)
{
	va_list args;
	int len;

	va_start(args, fmt);
	len = sysfs_vemit_at(buf, at, fmt, args);
	va_end(args);
	return len;
}

int sysfs_create_file(struct kobject *kobj, const struct attribute *attr) { (void)kobj; (void)attr; return 0; }
void sysfs_remove_file(struct kobject *kobj, const struct attribute *attr) { (void)kobj; (void)attr; }
int sysfs_create_bin_file(struct kobject *kobj, const struct bin_attribute *attr) { (void)kobj; (void)attr; return 0; }
void sysfs_remove_bin_file(struct kobject *kobj, const struct bin_attribute *attr) { (void)kobj; (void)attr; }
int sysfs_create_group(struct kobject *kobj, const struct attribute_group *grp) { (void)kobj; (void)grp; return 0; }
void sysfs_remove_group(struct kobject *kobj, const struct attribute_group *grp) { (void)kobj; (void)grp; }

void sysfs_remove_link(struct kobject *kobj, const char *name)
{
	(void)kobj;
	(void)name;
}

/* Equal, except that either string may end in one newline (what a shell echo writes). */
bool sysfs_streq(const char *s1, const char *s2)
{
	while (*s1 && *s1 == *s2) {
		s1++;
		s2++;
	}
	if (*s1 == *s2)
		return true;
	if (!*s1 && *s2 == '\n' && !s2[1])
		return true;
	return *s1 == '\n' && !s1[1] && !*s2;
}

int sysfs_create_link(struct kobject *kobj, struct kobject *target, const char *name)
{
	(void)kobj;
	(void)target;
	(void)name;
	return 0;
}

int device_create_file(struct device *dev, const struct device_attribute *attr) { (void)dev; (void)attr; return 0; }
void device_remove_file(struct device *dev, const struct device_attribute *attr) { (void)dev; (void)attr; }
int devm_device_add_group(struct device *dev, const struct attribute_group *grp) { (void)dev; (void)grp; return 0; }

struct dentry *debugfs_create_dir(const char *name, struct dentry *parent)
{
	(void)name;
	(void)parent;
	return ERR_PTR(-ENODEV);
}

struct dentry *debugfs_create_file(const char *name, umode_t mode, struct dentry *parent, void *data,
				   const struct file_operations *fops)
{
	(void)name;
	(void)mode;
	(void)parent;
	(void)data;
	(void)fops;
	return ERR_PTR(-ENODEV);
}

void debugfs_create_file_size(const char *name, umode_t mode, struct dentry *parent, void *data,
			      const struct file_operations *fops, loff_t file_size)
{
	(void)file_size;
	debugfs_create_file(name, mode, parent, data, fops);
}

void debugfs_create_atomic_t(const char *name, umode_t mode, struct dentry *parent, atomic_t *value)
{
	debugfs_create_file(name, mode, parent, value, NULL);
}

void debugfs_create_bool(const char *name, umode_t mode, struct dentry *parent, bool *value)
{
	debugfs_create_file(name, mode, parent, value, NULL);
}

struct dentry *debugfs_create_file_unsafe(const char *name, umode_t mode, struct dentry *parent, void *data,
					  const struct file_operations *fops)
{
	return debugfs_create_file(name, mode, parent, data, fops);
}

const struct file_operations relay_file_operations = { .owner = THIS_MODULE };
const char power_group_name[] = "power";

static void created_kobject_release(struct kobject *kobj)
{
	kfree(kobj);
}

static const struct kobj_type created_kobject_type = {
	.release = created_kobject_release,
	.sysfs_ops = &kobj_sysfs_ops,
};

struct kobject *kobject_create_and_add(const char *name, struct kobject *parent)
{
	struct kobject *kobj = kzalloc(sizeof(*kobj), GFP_KERNEL);

	if (!kobj)
		return NULL;
	if (kobject_init_and_add(kobj, &created_kobject_type, parent, "%s", name)) {
		kobject_put(kobj);
		return NULL;
	}
	return kobj;
}

int sysfs_create_files(struct kobject *kobj, const struct attribute *const *ptr)
{
	(void)kobj; (void)ptr;
	return 0;
}

int sysfs_merge_group(struct kobject *kobj, const struct attribute_group *grp)
{
	(void)kobj; (void)grp;
	return 0;
}

int device_create_bin_file(struct device *dev, const struct bin_attribute *attr)
{
	(void)dev; (void)attr;
	return 0;
}

void device_remove_bin_file(struct device *dev, const struct bin_attribute *attr)
{
	(void)dev; (void)attr;
}

const int sysctl_vals[] = { 0, 1, 2, 3, 4, 100, 200, 1000, 3000, INT_MAX, 65535, -1 };

int proc_dointvec_minmax(const struct ctl_table *ctl, int write, void *buffer, size_t *lenp, loff_t *ppos)
{
	(void)ctl; (void)write; (void)buffer; (void)lenp; (void)ppos;
	return -ENODEV;
}

struct ctl_table_header *register_sysctl(const char *path, struct ctl_table *table)
{
	(void)path; (void)table;
	return NULL;
}

void unregister_sysctl_table(struct ctl_table_header *header)
{
	(void)header;
}

void debugfs_remove(struct dentry *dentry) { (void)dentry; }

// seq_file only backs debugfs files, which never open here: the writers have no buffer to fill.
void seq_printf(struct seq_file *m, const char *fmt, ...) { (void)m; (void)fmt; }
void seq_puts(struct seq_file *m, const char *s) { (void)m; (void)s; }
void seq_putc(struct seq_file *m, char c) { (void)m; (void)c; }
int seq_write(struct seq_file *seq, const void *data, size_t len) { (void)seq; (void)data; (void)len; return 0; }

int single_open(struct file *file, int (*show)(struct seq_file *, void *), void *data)
{
	(void)file; (void)show; (void)data;
	return -ENODEV;
}

int single_open_size(struct file *file, int (*show)(struct seq_file *, void *), void *data, size_t size)
{
	(void)file; (void)show; (void)data; (void)size;
	return -ENODEV;
}

int single_release(struct inode *inode, struct file *file)
{
	(void)inode; (void)file;
	return 0;
}

ssize_t seq_read(struct file *file, char __user *buf, size_t size, loff_t *ppos)
{
	(void)file;
	(void)buf;
	(void)size;
	(void)ppos;
	return -ENODEV;
}

loff_t seq_lseek(struct file *file, loff_t offset, int whence)
{
	(void)file;
	(void)offset;
	(void)whence;
	return -ENODEV;
}

// Osum does not suspend through the module yet, so no PM transition is ever announced to a notifier.
int register_pm_notifier(struct notifier_block *nb) { (void)nb; return 0; }
int unregister_pm_notifier(struct notifier_block *nb) { (void)nb; return 0; }
