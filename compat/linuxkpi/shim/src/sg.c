#include "lkpi_common.h"
#include <linux/scatterlist.h>
#include <linux/dma-mapping.h>

#define SG_FLAG_MASK (SG_CHAIN | SG_END)

void sg_init_table(struct scatterlist *sgl, unsigned int nents)
{
	memset(sgl, 0, nents * sizeof(*sgl));
	if (nents)
		sgl[nents - 1].page_link = SG_END;
}

void sg_assign_page(struct scatterlist *sg, struct page *page)
{
	sg->page_link = (sg->page_link & SG_FLAG_MASK) | (unsigned long)page;
}

void sg_set_page(struct scatterlist *sg, struct page *page, unsigned int len, unsigned int offset)
{
	sg_assign_page(sg, page);
	sg->offset = offset;
	sg->length = len;
}

void sg_mark_end(struct scatterlist *sg)
{
	sg->page_link = (sg->page_link | SG_END) & ~SG_CHAIN;
}

void *sg_virt(struct scatterlist *sg)
{
	return (u8 *)page_address(sg_page(sg)) + sg->offset;
}

void sg_set_folio(struct scatterlist *sg, struct folio *folio, size_t len, size_t offset)
{
	sg_set_page(sg, (struct page *)folio, (unsigned int)len, (unsigned int)offset);
}

void sg_chain(struct scatterlist *prv, unsigned int prv_nents, struct scatterlist *sgl)
{
	prv[prv_nents - 1].offset = 0;
	prv[prv_nents - 1].length = 0;
	prv[prv_nents - 1].page_link = ((unsigned long)sgl | SG_CHAIN) & ~SG_END;
}

struct scatterlist *sg_next(struct scatterlist *sg)
{
	if (sg_is_last(sg))
		return NULL;
	sg++;
	if (sg_is_chain(sg))
		sg = sg_chain_ptr(sg);
	return sg;
}

int sg_nents(struct scatterlist *sg)
{
	int nents = 0;

	for (; sg; sg = sg_next(sg))
		nents++;
	return nents;
}

size_t sg_pcopy_from_buffer(struct scatterlist *sgl, unsigned int nents, const void *buf, size_t buflen, loff_t skip)
{
	struct scatterlist *sg = sgl;
	size_t copied = 0;
	unsigned int i;

	for (i = 0; sg && i < nents && copied < buflen; i++, sg = sg_next(sg)) {
		size_t room = sg->length;
		size_t chunk;

		if ((size_t)skip >= room) {
			skip -= room;
			continue;
		}
		chunk = min(room - (size_t)skip, buflen - copied);
		memcpy((u8 *)page_address(sg_page(sg)) + sg->offset + skip, (const u8 *)buf + copied, chunk);
		copied += chunk;
		skip = 0;
	}
	return copied;
}

static void free_table_arrays(struct scatterlist *first)
{
	struct scatterlist *iter = first;
	struct scatterlist *array = first;
	struct scatterlist *next;

	while (iter) {
		if (sg_page(iter))
			__free_pages(sg_page(iter), 0);
		next = sg_next(iter);
		if (next != iter + 1) {
			kfree(array);
			array = next;
		}
		iter = next;
	}
}

void sgl_free(struct scatterlist *sgl)
{
	if (sgl)
		free_table_arrays(sgl);
}

int sg_alloc_table(struct sg_table *table, unsigned int nents, gfp_t gfp_mask)
{
	struct scatterlist *prev = NULL;
	unsigned int left = nents;

	memset(table, 0, sizeof(*table));
	if (!nents)
		return 0;
	while (left) {
		unsigned int chunk = left;
		struct scatterlist *sgl;

		if (chunk > SG_MAX_SINGLE_ALLOC)
			chunk = SG_MAX_SINGLE_ALLOC;
		sgl = kzalloc(chunk * sizeof(*sgl), gfp_mask);
		if (!sgl) {
			sg_free_table(table);
			return -ENOMEM;
		}
		sg_init_table(sgl, chunk);
		if (!table->sgl)
			table->sgl = sgl;
		if (prev)
			sg_chain(prev, SG_MAX_SINGLE_ALLOC, sgl);
		if (left > SG_MAX_SINGLE_ALLOC) {
			left -= SG_MAX_SINGLE_ALLOC - 1;
			prev = sgl;
		} else {
			left = 0;
		}
		table->orig_nents = nents - left;
	}
	table->nents = nents;
	return 0;
}

/* The arrays are counted by orig_nents, as in Linux. The end mark says nothing about them: a driver that merged neighbouring
 * pages sets it on the last entry it used (i915), and there may be arrays behind that one. */
void sg_free_table(struct sg_table *table)
{
	struct scatterlist *array = table->sgl;
	unsigned int left = table->orig_nents;

	while (array) {
		struct scatterlist *next = NULL;

		if (left > SG_MAX_SINGLE_ALLOC) {
			next = sg_chain_ptr(&array[SG_MAX_SINGLE_ALLOC - 1]);
			left -= SG_MAX_SINGLE_ALLOC - 1;
		}
		kfree(array);
		array = next;
	}
	table->sgl = NULL;
	table->nents = 0;
	table->orig_nents = 0;
}

int sg_alloc_table_from_pages_segment(struct sg_table *sgt, struct page **pages, unsigned int n_pages,
				      unsigned int offset, unsigned long size, unsigned int max_segment, gfp_t gfp_mask)
{
	struct scatterlist *sg;
	unsigned int i;
	int rc;

	(void)max_segment;
	rc = sg_alloc_table(sgt, n_pages, gfp_mask);
	if (rc)
		return rc;
	sg = sgt->sgl;
	for (i = 0; i < n_pages && sg; i++, sg = sg_next(sg)) {
		unsigned int off = (i == 0) ? offset : 0;
		unsigned int len = PAGE_SIZE - off;

		if ((unsigned long)len > size)
			len = (unsigned int)size;
		sg_set_page(sg, pages[i], len, off);
		size -= len;
	}
	return 0;
}

void __sg_page_iter_start(struct sg_page_iter *piter, struct scatterlist *sglist, unsigned int nents, unsigned long pgoffset)
{
	piter->__pg_advance = 0;
	piter->__nents = nents;
	piter->sg = sglist;
	piter->sg_pgoffset = (unsigned int)pgoffset;
}

static unsigned int sg_page_count(struct scatterlist *sg)
{
	return (sg->offset + sg->length + PAGE_SIZE - 1) >> PAGE_SHIFT;
}

bool __sg_page_iter_next(struct sg_page_iter *piter)
{
	if (!piter->__nents || !piter->sg)
		return false;
	piter->sg_pgoffset += piter->__pg_advance;
	piter->__pg_advance = 1;
	while (piter->sg_pgoffset >= sg_page_count(piter->sg)) {
		piter->sg_pgoffset -= sg_page_count(piter->sg);
		piter->sg = sg_next(piter->sg);
		if (!--piter->__nents || !piter->sg)
			return false;
	}
	return true;
}

bool __sg_page_iter_dma_next(struct sg_dma_page_iter *dma_iter)
{
	return __sg_page_iter_next(&dma_iter->base);
}

int dma_map_sg_attrs(struct device *dev, struct scatterlist *sg, int nents, enum dma_data_direction dir, unsigned long attrs)
{
	struct scatterlist *s;
	int i;

	(void)dev;
	(void)dir;
	(void)attrs;
	for_each_sg(sg, s, nents, i)
		s->dma_address = (dma_addr_t)(unsigned long)sg_virt(s);
	return nents;
}

void dma_unmap_sg(struct device *dev, struct scatterlist *sg, int nents, enum dma_data_direction dir)
{
	(void)dev;
	(void)sg;
	(void)nents;
	(void)dir;
}

size_t dma_max_mapping_size(struct device *dev)
{
	(void)dev;
	return ~0UL;
}

int dma_map_sgtable(struct device *dev, struct sg_table *sgt, enum dma_data_direction dir, unsigned long attrs)
{
	int nents = dma_map_sg_attrs(dev, sgt->sgl, (int)sgt->orig_nents, dir, attrs);

	if (nents <= 0 && sgt->orig_nents > 0)
		return -EINVAL;
	sgt->nents = (unsigned int)nents;
	return 0;
}

void dma_unmap_sgtable(struct device *dev, struct sg_table *sgt, enum dma_data_direction dir, unsigned long attrs)
{
	(void)dev;
	(void)sgt;
	(void)dir;
	(void)attrs;
}

void _devcd_free_sgtable(void *data)
{
	free_table_arrays(data);
}

void dev_coredumpsg(struct device *dev, struct scatterlist *table, size_t datalen, gfp_t gfp)
{
	(void)dev;
	(void)datalen;
	(void)gfp;
	_devcd_free_sgtable(table);
}
