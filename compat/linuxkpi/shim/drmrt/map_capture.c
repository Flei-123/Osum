// SPDX-License-Identifier: GPL-2.0-only
// Linux maps GEM pages on demand (vm_ops->fault + vmf_insert_pfn). The kernel here maps a whole range at once, so the fault
// handler is asked for every page up front and vmf_insert_pfn only records what it was given. The kernel maps one run of
// contiguous pages; a driver with scattered backing is refused instead of being half mapped.
#include <linux/errno.h>
#include <linux/mm.h>
#include <osum/mapcapture.h>

struct capture {
	struct vm_area_struct *vma;
	unsigned long first_pfn;
	unsigned long inserted;
	/* Page index the running fault is for; set to -1 when it was inserted. */
	unsigned long wanted;
	int scattered;
};

static struct capture *active;

vm_fault_t vmf_insert_pfn_prot(struct vm_area_struct *vma, unsigned long addr, unsigned long pfn, pgprot_t pgprot)
{
	unsigned long index = (addr - vma->vm_start) >> PAGE_SHIFT;

	(void)pgprot;
	if (!active || active->vma != vma || addr < vma->vm_start || addr >= vma->vm_end)
		return VM_FAULT_SIGBUS;
	if (!active->inserted)
		active->first_pfn = pfn - index;
	else if (active->first_pfn != pfn - index)
		active->scattered = 1;
	if (active->wanted == index)
		active->wanted = -1UL;
	active->inserted++;
	return VM_FAULT_NOPAGE;
}

static int fault_every_page(struct capture *capture)
{
	struct vm_area_struct *vma = capture->vma;
	unsigned long i;

	if (!vma->vm_ops || !vma->vm_ops->fault)
		return -EFAULT;
	for (i = 0; i < vma_pages(vma); i++) {
		struct vm_fault vmf = { .vma = vma, .pgoff = vma->vm_pgoff + i, .address = vma->vm_start + (i << PAGE_SHIFT) };

		capture->wanted = i;
		if (vma->vm_ops->fault(&vmf) != VM_FAULT_NOPAGE || capture->wanted != -1UL)
			return -EFAULT;
	}
	return 0;
}

int lkpi_map_capture(struct vm_area_struct *vma, int (*mmap)(struct vm_area_struct *vma, void *arg), void *arg,
		     unsigned long long *phys)
{
	struct capture capture = { .vma = vma, .wanted = -1UL };
	int rc;

	active = &capture;
	rc = mmap(vma, arg);
	/* A refused mmap call has dropped its own references: the caller must not run vm_ops->close for it. */
	if (rc)
		vma->vm_ops = NULL;
	else if (capture.inserted < vma_pages(vma))
		rc = fault_every_page(&capture);
	active = NULL;
	if (rc)
		return rc;
	if (capture.scattered)
		return -EOPNOTSUPP;
	*phys = (unsigned long long)capture.first_pfn << PAGE_SHIFT;
	return 0;
}
