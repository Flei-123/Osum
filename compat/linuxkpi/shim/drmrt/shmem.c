// SPDX-License-Identifier: GPL-2.0-only
// Real page-backed shmem files for i915 GEM objects (i915_gem_shmem.c): allocates, caches and releases real pages
// per address_space, freeing all backing pages when the shmem file is fput().
#include <linux/anon_inodes.h>
#include <linux/errno.h>
#include <linux/file.h>
#include <linux/fs.h>
#include <linux/mm.h>
#include <linux/pagemap.h>
#include <linux/shmem_fs.h>
#include <linux/slab.h>

#define AS_UNEVICTABLE (1UL << 0)

struct shmem_store {
	struct page **pages;
	unsigned long nr_pages;
};

static int shmem_file_release(struct inode *inode, struct file *file)
{
	struct shmem_store *store = file ? file->private_data : NULL;
	unsigned long i;

	(void)inode;
	if (!store)
		return 0;
	for (i = 0; i < store->nr_pages; i++) {
		if (store->pages[i])
			put_page(store->pages[i]);
	}
	kvfree(store->pages);
	kfree(store);
	return 0;
}

static vm_fault_t shmem_fault(struct vm_fault *vmf)
{
	struct address_space *mapping = vmf->vma->vm_file->f_mapping;
	struct page *page = shmem_read_mapping_page_gfp(mapping, vmf->pgoff, mapping_gfp_mask(mapping));
	vm_fault_t result;

	if (IS_ERR(page))
		return VM_FAULT_SIGBUS;
	result = vmf_insert_pfn(vmf->vma, vmf->address, page_to_pfn(page));
	/* The file keeps its own reference, and the mapping keeps the file. */
	put_page(page);
	return result;
}

static const struct vm_operations_struct shmem_vm_ops = {
	.fault = shmem_fault,
};

static int shmem_mmap(struct file *file, struct vm_area_struct *vma)
{
	(void)file;
	vma->vm_ops = &shmem_vm_ops;
	return 0;
}

static const struct file_operations shmem_fops = {
	.mmap = shmem_mmap,
	.release = shmem_file_release,
};

struct file *shmem_file_setup(const char *name, loff_t size, unsigned long flags)
{
	struct shmem_store *store;
	struct file *file;
	unsigned long nr_pages;

	(void)flags;
	if (size < 0)
		return ERR_PTR(-EINVAL);
	nr_pages = ((unsigned long)size + PAGE_SIZE - 1) >> PAGE_SHIFT;
	store = kzalloc(sizeof(*store), GFP_KERNEL);
	if (!store)
		return ERR_PTR(-ENOMEM);
	if (nr_pages) {
		store->pages = kvcalloc(nr_pages, sizeof(*store->pages), GFP_KERNEL);
		if (!store->pages) {
			kfree(store);
			return ERR_PTR(-ENOMEM);
		}
	}
	store->nr_pages = nr_pages;
	file = anon_inode_getfile(name ? name : "shmem", &shmem_fops, store, O_RDWR);
	if (IS_ERR(file)) {
		kvfree(store->pages);
		kfree(store);
		return file;
	}
	file->f_inode->i_size = size;
	file->f_inode->i_private = store;
	file->f_mapping->gfp_mask = GFP_HIGHUSER_MOVABLE;
	return file;
}

struct file *shmem_file_setup_with_mnt(struct vfsmount *mnt, const char *name, loff_t size, unsigned long flags)
{
	(void)mnt;
	return shmem_file_setup(name, size, flags);
}

static struct shmem_store *store_of(struct address_space *mapping)
{
	return (mapping && mapping->host) ? (struct shmem_store *)mapping->host->i_private : NULL;
}

struct page *shmem_read_mapping_page_gfp(struct address_space *mapping, unsigned long index, gfp_t gfp)
{
	struct shmem_store *store = store_of(mapping);
	struct page *page;

	if (!store || index >= store->nr_pages)
		return ERR_PTR(-EINVAL);
	page = store->pages[index];
	if (!page) {
		page = alloc_page(gfp);
		if (!page)
			return ERR_PTR(-ENOMEM);
		page->mapping = mapping;
		page->index = index;
		store->pages[index] = page;
	}
	get_page(page);
	return page;
}

struct folio *shmem_read_folio_gfp(struct address_space *mapping, unsigned long index, gfp_t gfp)
{
	struct page *page = shmem_read_mapping_page_gfp(mapping, index, gfp);

	if (IS_ERR(page))
		return ERR_CAST(page);
	return page_folio(page);
}

struct page *find_lock_page(struct address_space *mapping, unsigned long offset)
{
	struct shmem_store *store = store_of(mapping);
	struct page *page;

	if (!store || offset >= store->nr_pages || !store->pages[offset])
		return NULL;
	page = store->pages[offset];
	get_page(page);
	trylock_page(page);
	return page;
}

void shmem_truncate_range(struct inode *inode, loff_t start, loff_t end)
{
	struct shmem_store *store = inode ? (struct shmem_store *)inode->i_private : NULL;
	unsigned long first, last, i;

	if (!store || !store->nr_pages || start < 0)
		return;
	first = (unsigned long)start >> PAGE_SHIFT;
	if (end < 0 || ((unsigned long)end >> PAGE_SHIFT) >= store->nr_pages)
		last = store->nr_pages - 1;
	else
		last = (unsigned long)end >> PAGE_SHIFT;
	for (i = first; i <= last && i < store->nr_pages; i++) {
		if (store->pages[i]) {
			put_page(store->pages[i]);
			store->pages[i] = NULL;
		}
	}
}

gfp_t mapping_gfp_mask(struct address_space *mapping)
{
	return (mapping && mapping->gfp_mask) ? mapping->gfp_mask : GFP_HIGHUSER_MOVABLE;
}

gfp_t mapping_gfp_constraint(struct address_space *mapping, gfp_t gfp_mask)
{
	return mapping_gfp_mask(mapping) & gfp_mask;
}

void mapping_set_gfp_mask(struct address_space *mapping, gfp_t mask)
{
	if (mapping)
		mapping->gfp_mask = mask;
}

void mapping_set_unevictable(struct address_space *mapping)
{
	if (mapping)
		mapping->flags |= AS_UNEVICTABLE;
}

void mapping_clear_unevictable(struct address_space *mapping)
{
	if (mapping)
		mapping->flags &= ~AS_UNEVICTABLE;
}
