// SPDX-License-Identifier: GPL-2.0-only
// Linux maps GEM pages on demand (vm_ops->fault + vmf_insert_pfn, or apply_to_page_range in i915). The kernel here maps a whole
// range at once, so the fault handler is asked up front for every page that is still missing, and the functions that would write
// a page table entry only record the page they were given.
#include <linux/errno.h>
#include <linux/mm.h>
#include <osum/mapcapture.h>

#define PTE_ADDRESS_MASK 0x000FFFFFFFFFF000UL

struct capture {
	struct vm_area_struct *vma;
	/* Physical address of every page of the vma, 0 = not given yet. */
	u64 *pages;
};

static struct capture *active;

static bool record(unsigned long addr, u64 phys)
{
	if (!active || !phys || addr < active->vma->vm_start || addr >= active->vma->vm_end)
		return false;
	active->pages[(addr - active->vma->vm_start) >> PAGE_SHIFT] = phys;
	return true;
}

vm_fault_t vmf_insert_pfn_prot(struct vm_area_struct *vma, unsigned long addr, unsigned long pfn, pgprot_t pgprot)
{
	(void)pgprot;
	if (!active || active->vma != vma || !record(addr, (u64)pfn << PAGE_SHIFT))
		return VM_FAULT_SIGBUS;
	return VM_FAULT_NOPAGE;
}

int apply_to_page_range(struct mm_struct *mm, unsigned long address, unsigned long size, pte_fn_t fn, void *data)
{
	unsigned long addr;

	(void)mm;
	for (addr = address; addr < address + size; addr += PAGE_SIZE) {
		pte_t pte = { 0 };
		int rc = fn(&pte, addr, data);

		if (rc)
			return rc;
		if (!record(addr, pte.pte & PTE_ADDRESS_MASK))
			return -EFAULT;
	}
	return 0;
}

static int fault_missing_pages(struct capture *capture)
{
	struct vm_area_struct *vma = capture->vma;
	unsigned long i;

	for (i = 0; i < vma_pages(vma); i++) {
		struct vm_fault vmf = { .vma = vma, .pgoff = vma->vm_pgoff + i, .address = vma->vm_start + (i << PAGE_SHIFT) };

		/* One fault may have filled the whole range (i915). */
		if (capture->pages[i])
			continue;
		if (!vma->vm_ops || !vma->vm_ops->fault)
			return -EFAULT;
		if (vma->vm_ops->fault(&vmf) != VM_FAULT_NOPAGE || !capture->pages[i])
			return -EFAULT;
	}
	return 0;
}

int lkpi_map_capture(struct vm_area_struct *vma, int (*mmap)(struct vm_area_struct *vma, void *arg), void *arg, u64 *pages)
{
	struct capture capture = { .vma = vma, .pages = pages };
	int rc;

	active = &capture;
	rc = mmap(vma, arg);
	/* A refused mmap call has dropped its own references: the caller must not run vm_ops->close for it. */
	if (rc)
		vma->vm_ops = NULL;
	else
		rc = fault_missing_pages(&capture);
	active = NULL;
	return rc;
}
