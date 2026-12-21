// SPDX-License-Identifier: GPL-2.0-only
// Folio, page-flag, folio_batch, kmap and page-copy runtime on top of src/dma_mem.c pages.
#include <linux/mm.h>
#include <linux/string.h>

#define PG_LOCKED    (1UL << 0)
#define PG_DIRTY     (1UL << 1)
#define PG_RECLAIM   (1UL << 2)
#define PG_WRITEBACK (1UL << 3)
#define PG_ACCESSED  (1UL << 4)

static int pagefault_depth;

struct folio *folio_alloc(gfp_t gfp, unsigned int order)
{
	return (struct folio *)alloc_pages(gfp, order);
}

void folio_put(struct folio *folio)
{
	if (folio)
		put_page(&folio->page);
}

void *folio_address(const struct folio *folio)
{
	return folio ? page_address(&folio->page) : NULL;
}

long folio_nr_pages(const struct folio *folio)
{
	return folio ? (1L << folio->page.order) : 0;
}

unsigned long folio_pfn(const struct folio *folio)
{
	return folio ? page_to_pfn(&folio->page) : 0;
}

struct folio *page_folio(struct page *page)
{
	if (!page)
		return NULL;
	return (struct folio *)(page->head ? page->head : page);
}

struct folio *virt_to_folio(const void *addr)
{
	return page_folio(virt_to_page(addr));
}

size_t offset_in_folio(const struct folio *folio, const void *p)
{
	if (!folio || !p)
		return 0;
	return (size_t)((const u8 *)p - (const u8 *)folio_address(folio));
}

void folio_batch_init(struct folio_batch *fbatch)
{
	if (fbatch)
		fbatch->nr = 0;
}

unsigned int folio_batch_count(struct folio_batch *fbatch)
{
	return fbatch ? fbatch->nr : 0;
}

unsigned int folio_batch_space(struct folio_batch *fbatch)
{
	return fbatch ? (unsigned int)(ARRAY_SIZE(fbatch->folios) - fbatch->nr) : 0;
}

unsigned int folio_batch_add(struct folio_batch *fbatch, struct folio *folio)
{
	if (!fbatch)
		return 0;
	if (fbatch->nr < ARRAY_SIZE(fbatch->folios))
		fbatch->folios[fbatch->nr++] = folio;
	return folio_batch_space(fbatch);
}

void __folio_batch_release(struct folio_batch *fbatch)
{
	unsigned int i;

	if (!fbatch)
		return;
	for (i = 0; i < fbatch->nr; i++)
		folio_put(fbatch->folios[i]);
	fbatch->nr = 0;
}

void folio_batch_release(struct folio_batch *fbatch)
{
	if (fbatch && fbatch->nr)
		__folio_batch_release(fbatch);
}

void folio_mark_accessed(struct folio *folio)
{
	if (folio)
		folio->page.flags |= PG_ACCESSED;
}

void folio_mark_dirty(struct folio *folio)
{
	if (folio)
		folio->page.flags |= PG_DIRTY;
}

void SetPageReclaim(struct page *page)
{
	if (page)
		page->flags |= PG_RECLAIM;
}

void ClearPageReclaim(struct page *page)
{
	if (page)
		page->flags &= ~PG_RECLAIM;
}

bool PageWriteback(struct page *page)
{
	return page && (page->flags & PG_WRITEBACK) != 0;
}

int clear_page_dirty_for_io(struct page *page)
{
	int was_dirty;

	if (!page)
		return 0;
	was_dirty = (page->flags & PG_DIRTY) != 0;
	page->flags &= ~PG_DIRTY;
	return was_dirty;
}

bool page_mapped(struct page *page)
{
	(void)page;
	return false;
}

bool trylock_page(struct page *page)
{
	if (!page || (page->flags & PG_LOCKED))
		return false;
	page->flags |= PG_LOCKED;
	return true;
}

void unlock_page(struct page *page)
{
	if (page)
		page->flags &= ~PG_LOCKED;
}

void check_move_unevictable_folios(struct folio_batch *fbatch)
{
	(void)fbatch;
}

void pagefault_disable(void)
{
	pagefault_depth++;
}

void pagefault_enable(void)
{
	if (pagefault_depth > 0)
		pagefault_depth--;
}

/* Out-of-line symbols for units that call kmap/kunmap/kunmap_local without pulling in highmem.h. */
void *kmap(struct page *page)
{
	return page_address(page);
}

void kunmap(struct page *page)
{
	(void)page;
}

void *kmap_local_folio(struct folio *folio, size_t offset)
{
	return (u8 *)folio_address(folio) + offset;
}

void kunmap_local(const void *addr)
{
	(void)addr;
}

void memcpy_from_page(char *to, struct page *page, size_t offset, size_t len)
{
	memcpy(to, (const u8 *)page_address(page) + offset, len);
}

void memcpy_to_page(struct page *page, size_t offset, const char *from, size_t len)
{
	memcpy((u8 *)page_address(page) + offset, from, len);
}

void memcpy_to_folio(struct folio *folio, size_t offset, const char *from, size_t len)
{
	memcpy((u8 *)folio_address(folio) + offset, from, len);
}
