/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_MM_H
#define LKPI_LINUX_MM_H
#include <linux/kernel.h>
#include <linux/atomic.h>
#include <linux/slab.h>
#include <asm/page.h>
#include <linux/pgtable.h>
#include <linux/list.h>
#include <linux/numa.h>
#include <linux/gfp.h>
#if __has_include(<linux/sysinfo.h>)
#include <linux/sysinfo.h>
#endif
struct page { unsigned long flags; unsigned long private; atomic_t refcount; void *virtual; struct page *next; struct list_head lru; };
struct page *alloc_pages(gfp_t gfp, unsigned int order);
void __free_pages(struct page *page, unsigned int order);
void *page_address(const struct page *page);
void get_page(struct page *page);
void put_page(struct page *page);
int page_count(struct page *page);
#define __free_page(p) __free_pages((p), 0)
#define alloc_page(gfp) alloc_pages(gfp, 0)
#define set_page_private(p, v) ((p)->private = (v))
#define page_private(p) ((p)->private)
unsigned long __get_free_pages(gfp_t gfp, unsigned int order);
void free_pages(unsigned long addr, unsigned int order);
int get_order(unsigned long size);
void *kvmalloc(size_t size, gfp_t flags);
void *kvzalloc(size_t size, gfp_t flags);
void kvfree(const void *ptr);
#define kvmalloc_array(n, size, flags) kvmalloc((n) * (size), (flags))
#define kvcalloc(n, size, flags) kvzalloc((n) * (size), (flags))
typedef unsigned int vm_fault_t;
#define VM_NORESERVE 0x00200000
#define VM_FAULT_OOM 0x000001
#define VM_FAULT_SIGBUS 0x000002
#define VM_FAULT_HWPOISON 0x000010
#define VM_FAULT_HWPOISON_LARGE 0x000020
#define VM_FAULT_SIGSEGV 0x000040
#define VM_FAULT_NOPAGE 0x000100
#define VM_FAULT_FALLBACK 0x000800
#define VM_FAULT_ERROR (VM_FAULT_OOM | VM_FAULT_SIGBUS | VM_FAULT_SIGSEGV | VM_FAULT_HWPOISON | VM_FAULT_HWPOISON_LARGE | VM_FAULT_FALLBACK)
#define VM_FAULT_RETRY 0x000400
struct vm_area_struct;
struct vm_fault;
#define VM_READ 0x00000001UL
#define VM_WRITE 0x00000002UL
#define VM_SHARED 0x00000008UL
#define VM_IO 0x00004000UL
#define VM_DONTEXPAND 0x00040000UL
#define VM_PFNMAP 0x00000400UL
#define VM_MAP 0x00000004UL
#define FAULT_FLAG_ALLOW_RETRY 0x04
#define FAULT_FLAG_RETRY_NOWAIT 0x08
#define FAULT_FLAG_KILLABLE 0x10
#define FAULT_FLAG_TRIED 0x20
#define VM_DONTDUMP 0x04000000UL
struct vm_operations_struct;
struct mm_struct;
struct vm_area_struct {
	unsigned long vm_start;
	unsigned long vm_end;
	unsigned long vm_pgoff;
	unsigned long vm_flags;
	pgprot_t vm_page_prot;
	struct mm_struct *vm_mm;
	struct file *vm_file;
	void *vm_private_data;
	const struct vm_operations_struct *vm_ops;
};
struct vm_fault { struct vm_area_struct *vma; unsigned int flags; unsigned long pgoff; unsigned long address; struct page *page; };
struct vm_operations_struct {
	void (*open)(struct vm_area_struct *area);
	void (*close)(struct vm_area_struct *area);
	vm_fault_t (*fault)(struct vm_fault *vmf);
	vm_fault_t (*huge_fault)(struct vm_fault *vmf, unsigned int order);
	vm_fault_t (*map_pages)(struct vm_fault *vmf, unsigned long start_pgoff, unsigned long end_pgoff);
	int (*access)(struct vm_area_struct *vma, unsigned long addr, void *buf, int len, int write);
};
void si_meminfo(struct sysinfo *val);
pgprot_t vm_get_page_prot(unsigned long vm_flags);
#include <linux/shrinker.h>
#endif
