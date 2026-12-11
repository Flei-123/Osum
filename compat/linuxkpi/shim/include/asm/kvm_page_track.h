/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ASM_KVM_PAGE_TRACK_H
#define LKPI_ASM_KVM_PAGE_TRACK_H
#include <linux/types.h>
#include <linux/list.h>
/* KVM write-protection tracking used by GVT-g's shadow page tables: the layout as Linux 6.12, there is no KVM in the kernel. */
typedef u64 gpa_t;
typedef u64 gfn_t;
struct kvm;
struct kvm_page_track_notifier_node {
	struct hlist_node node;
	void (*track_write)(gpa_t gpa, const u8 *new, int bytes, struct kvm_page_track_notifier_node *node);
	void (*track_remove_region)(gfn_t gfn, unsigned long nr_pages, struct kvm_page_track_notifier_node *node);
};
int kvm_page_track_register_notifier(struct kvm *kvm, struct kvm_page_track_notifier_node *n);
void kvm_page_track_unregister_notifier(struct kvm *kvm, struct kvm_page_track_notifier_node *n);
int kvm_write_track_add_gfn(struct kvm *kvm, gfn_t gfn);
int kvm_write_track_remove_gfn(struct kvm *kvm, gfn_t gfn);
#endif
