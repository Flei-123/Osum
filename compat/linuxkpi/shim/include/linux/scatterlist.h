/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_SCATTERLIST_H
#define LKPI_LINUX_SCATTERLIST_H
#include <linux/mm.h>
struct scatterlist { unsigned long page_link; unsigned int offset; unsigned int length; dma_addr_t dma_address; };
struct sg_table { struct scatterlist *sgl; unsigned int nents; unsigned int orig_nents; };
void sg_init_table(struct scatterlist *sgl, unsigned int nents);
void sg_chain(struct scatterlist *prv, unsigned int prv_nents, struct scatterlist *sgl);
void sg_set_page(struct scatterlist *sg, struct page *page, unsigned int len, unsigned int offset);
void sg_assign_page(struct scatterlist *sg, struct page *page);
void sg_mark_end(struct scatterlist *sg);
void *sg_virt(struct scatterlist *sg);
struct folio;
void sg_set_folio(struct scatterlist *sg, struct folio *folio, size_t len, size_t offset);
int sg_alloc_table(struct sg_table *table, unsigned int nents, gfp_t gfp_mask);
void sg_free_table(struct sg_table *table);
int sg_alloc_table_from_pages_segment(struct sg_table *sgt, struct page **pages, unsigned int n_pages,
				      unsigned int offset, unsigned long size, unsigned int max_segment, gfp_t gfp_mask);
struct scatterlist *sg_next(struct scatterlist *sg);
int sg_nents(struct scatterlist *sg);
size_t sg_pcopy_from_buffer(struct scatterlist *sgl, unsigned int nents, const void *buf, size_t buflen, loff_t skip);
void sgl_free(struct scatterlist *sgl);
#define SG_CHAIN 0x01UL
#define SG_END 0x02UL
#define sg_page(sg) ((struct page *)((sg)->page_link & ~(SG_CHAIN | SG_END)))
#define sg_is_chain(sg) ((sg)->page_link & SG_CHAIN)
#define sg_is_last(sg) ((sg)->page_link & SG_END)
#define sg_chain_ptr(sg) ((struct scatterlist *)((sg)->page_link & ~(SG_CHAIN | SG_END)))
#define sg_dma_address(sg) ((sg)->dma_address)
#define sg_dma_len(sg) ((sg)->length)
#define for_each_sg(sglist, sg, nr, i) for ((i) = 0, (sg) = (sglist); (i) < (nr); (i)++, (sg) = sg_next(sg))
struct sg_page_iter { struct scatterlist *sg; unsigned int sg_pgoffset; unsigned int __nents; int __pg_advance; };
struct sg_dma_page_iter { struct sg_page_iter base; };
bool __sg_page_iter_next(struct sg_page_iter *piter);
bool __sg_page_iter_dma_next(struct sg_dma_page_iter *dma_iter);
void __sg_page_iter_start(struct sg_page_iter *piter, struct scatterlist *sglist, unsigned int nents, unsigned long pgoffset);
#define sg_page_iter_page(piter) nth_page(sg_page((piter)->sg), (piter)->sg_pgoffset)
#define sg_page_iter_dma_address(dma_iter) (sg_dma_address((dma_iter)->base.sg) + ((dma_iter)->base.sg_pgoffset << PAGE_SHIFT))
#define for_each_sg_page(sglist, piter, nents, pgoffset) \
	for (__sg_page_iter_start((piter), (sglist), (nents), (pgoffset)); __sg_page_iter_next(piter);)
#define for_each_sgtable_page(sgt, piter, pgoffset) for_each_sg_page((sgt)->sgl, piter, (sgt)->orig_nents, pgoffset)
#define for_each_sgtable_sg(sgt, sg, i) for_each_sg((sgt)->sgl, sg, (sgt)->orig_nents, i)
#define for_each_sgtable_dma_sg(sgt, sg, i) for_each_sg((sgt)->sgl, sg, (sgt)->nents, i)
#define for_each_sgtable_dma_page(sgt, dma_iter, pgoffset) \
	for (__sg_page_iter_start(&(dma_iter)->base, (sgt)->sgl, (sgt)->nents, (pgoffset)); __sg_page_iter_dma_next(dma_iter);)
#ifndef SG_MAX_SINGLE_ALLOC
#define SG_MAX_SINGLE_ALLOC (PAGE_SIZE / sizeof(struct scatterlist))
#endif
#endif
