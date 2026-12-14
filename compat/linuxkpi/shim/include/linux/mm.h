/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_MM_H
#define LKPI_LINUX_MM_H
#include <linux/sizes.h>
#include <linux/kernel.h>
#include <linux/atomic.h>
#include <linux/slab.h>
#include <asm/page.h>
#include <linux/pgtable.h>
#include <linux/list.h>
#include <linux/numa.h>
#include <linux/gfp.h>
#include <linux/pfn.h>
#if __has_include(<linux/sysinfo.h>)
#include <linux/sysinfo.h>
#endif
struct address_space;
struct page { void *zone_device_data; struct address_space *mapping; unsigned long index; unsigned long flags; unsigned long private; atomic_t refcount; void *virtual; struct page *next; struct list_head lru; };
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
/* Linux: retry allowed and not yet tried once. */
static inline bool fault_flag_allow_retry_first(unsigned int flags) { return (flags & FAULT_FLAG_ALLOW_RETRY) && !(flags & FAULT_FLAG_TRIED); }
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
static inline unsigned long vma_pages(const struct vm_area_struct *vma) { return (vma->vm_end - vma->vm_start) >> PAGE_SHIFT; }
static inline void vm_flags_set(struct vm_area_struct *vma, unsigned long flags) { vma->vm_flags |= flags; }
static inline void vm_flags_clear(struct vm_area_struct *vma, unsigned long flags) { vma->vm_flags &= ~flags; }
/* No high memory on x86_64; init_on_free is a boot option the shim does not have (CONFIG_INIT_ON_FREE_DEFAULT_ON=n). */
#define PageHighMem(page) 0
static inline bool want_init_on_free(void) { return false; }
#ifndef untagged_addr
/* No LAM/TBI on x86_64 targets: user addresses carry no tag bits. */
#define untagged_addr(addr) (addr)
#endif
/* Single NUMA node; kvmem allocates from the linear heap so there is no separate vmalloc area. */
static inline int pfn_to_nid(unsigned long pfn) { (void)pfn; return 0; }
static inline int pfn_valid(unsigned long pfn) { return pfn != 0; }
static inline int page_is_ram(unsigned long pfn) { return pfn != 0 ? 1 : 0; }
static inline bool is_vmalloc_addr(const void *x) { (void)x; return false; }
static inline void mark_page_accessed(struct page *page) { (void)page; }
static inline int set_page_dirty(struct page *page) { (void)page; return 0; }
/* No user mm_struct / VMA page-fault mapping in the module runtime yet. */
static inline void mmap_read_lock(struct mm_struct *mm) { (void)mm; }
static inline void mmap_read_unlock(struct mm_struct *mm) { (void)mm; }
static inline bool mmget_not_zero(struct mm_struct *mm) { (void)mm; return false; }
static inline void mmput(struct mm_struct *mm) { (void)mm; }
static inline struct vm_area_struct *vma_lookup(struct mm_struct *mm, unsigned long addr) { (void)mm; (void)addr; return NULL; }
static inline void unmap_mapping_range(struct address_space *mapping, loff_t const holebegin, loff_t const holelen, int even_cows) { (void)mapping; (void)holebegin; (void)holelen; (void)even_cows; }
static inline vm_fault_t vmf_insert_pfn_prot(struct vm_area_struct *vma, unsigned long addr, unsigned long pfn, pgprot_t pgprot) { (void)vma; (void)addr; (void)pfn; (void)pgprot; return VM_FAULT_SIGBUS; }
struct vm_operations_struct {
	void (*open)(struct vm_area_struct *area);
	void (*close)(struct vm_area_struct *area);
	vm_fault_t (*fault)(struct vm_fault *vmf);
	vm_fault_t (*huge_fault)(struct vm_fault *vmf, unsigned int order);
	vm_fault_t (*map_pages)(struct vm_fault *vmf, unsigned long start_pgoff, unsigned long end_pgoff);
	int (*access)(struct vm_area_struct *vma, unsigned long addr, void *buf, int len, int write);
};
struct sysinfo;
void si_meminfo(struct sysinfo *val);
pgprot_t vm_get_page_prot(unsigned long vm_flags);
#include <linux/shrinker.h>
#ifndef VM_NONE
#define VM_NONE 0x00000000UL
#endif
#ifndef VM_EXEC
#define VM_EXEC 0x00000004UL
#endif
#ifndef VM_MAYREAD
#define VM_MAYREAD 0x00000010UL
#endif
#ifndef VM_MAYWRITE
#define VM_MAYWRITE 0x00000020UL
#endif
static inline bool is_cow_mapping(unsigned long flags) { return (flags & (VM_SHARED | VM_MAYWRITE)) == VM_MAYWRITE; }
#ifndef VM_MAYEXEC
#define VM_MAYEXEC 0x00000040UL
#endif
#ifndef VM_MAYSHARE
#define VM_MAYSHARE 0x00000080UL
#endif
#ifndef VM_GROWSDOWN
#define VM_GROWSDOWN 0x00000100UL
#endif
#ifndef VM_LOCKED
#define VM_LOCKED 0x00002000UL
#endif
#ifndef VM_DONTCOPY
#define VM_DONTCOPY 0x00020000UL
#endif
#ifndef VM_ACCOUNT
#define VM_ACCOUNT 0x00100000UL
#endif
#ifndef VM_MIXEDMAP
#define VM_MIXEDMAP 0x10000000UL
#endif
#ifndef VM_HUGEPAGE
#define VM_HUGEPAGE 0x20000000UL
#endif
#ifndef VM_NOHUGEPAGE
#define VM_NOHUGEPAGE 0x40000000UL
#endif
#ifndef VM_ACCESS_FLAGS
#define VM_ACCESS_FLAGS (VM_READ | VM_WRITE | VM_EXEC)
#endif
struct vma_iterator {
	struct mm_struct *mm;
	unsigned long addr;
};
#define VMA_ITERATOR(name, _mm, _start) struct vma_iterator name = { .mm = _mm, .addr = _start }
struct vm_area_struct *vma_next(struct vma_iterator *vmi);
#define for_each_vma_range(__vmi, __vma, __end) while (((__vma) = vma_next(&(__vmi))) != NULL && (__vma)->vm_start < (__end))
struct folio;
struct folio_batch {
	unsigned char nr;
	unsigned char i;
	bool percpu_pvec_drained;
	struct folio *folios[31];
};
/* get_user_pages() flags, same bit positions as 6.12 mm_types.h. */
enum {
	FOLL_WRITE = 1 << 0,
	FOLL_GET = 1 << 1,
	FOLL_DUMP = 1 << 2,
	FOLL_FORCE = 1 << 3,
	FOLL_NOWAIT = 1 << 4,
	FOLL_NOFAULT = 1 << 5,
	FOLL_HWPOISON = 1 << 6,
	FOLL_ANON = 1 << 7,
	FOLL_LONGTERM = 1 << 8,
	FOLL_SPLIT_PMD = 1 << 9,
	FOLL_INTERRUPTIBLE = 1 << 11,
	FOLL_HONOR_NUMA_FAULT = 1 << 12,
};
#endif
