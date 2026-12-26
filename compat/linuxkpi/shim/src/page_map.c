// SPDX-License-Identifier: GPL-2.0-only
// struct page by frame number, as Linux keeps it (SPARSEMEM): one array of struct pages per section, made when the first
// page of the section is allocated. Drivers merge neighbouring frames of different allocations into one scatterlist entry and
// reach the later pages by number, so the page of a frame must not depend on which allocation the frame came from.
#include "lkpi_common.h"
#include <linux/mm.h>

#define SECTION_PAGES 1024UL
/* 4 GiB. Module memory lies below 1 GiB (kernel mm/mmframe.fi low_limit), host tests link below 4 GiB. */
#define SECTION_COUNT 1024UL

static struct page *sections[SECTION_COUNT];

static struct page *section_make(unsigned long section)
{
	struct page *pages = kzalloc(SECTION_PAGES * sizeof(*pages), GFP_KERNEL);
	unsigned long i;

	if (!pages)
		return NULL;
	for (i = 0; i < SECTION_PAGES; i++)
		pages[i].virtual = (void *)((section * SECTION_PAGES + i) << PAGE_SHIFT);
	sections[section] = pages;
	return pages;
}

/* The struct page of a frame, allocated or not; NULL when the section cannot be made. */
static struct page *page_slot(unsigned long pfn)
{
	unsigned long section = pfn / SECTION_PAGES;
	struct page *pages;

	if (section >= SECTION_COUNT) {
		_printk("lkpi: frame %lx is outside the page map\n", pfn);
		return NULL;
	}
	pages = sections[section] ? sections[section] : section_make(section);
	return pages ? pages + pfn % SECTION_PAGES : NULL;
}

/* NULL for a frame no page allocation owns (heap memory, device memory). */
struct page *pfn_to_page(unsigned long pfn)
{
	unsigned long section = pfn / SECTION_PAGES;
	struct page *page;

	if (section >= SECTION_COUNT || !sections[section])
		return NULL;
	page = sections[section] + pfn % SECTION_PAGES;
	return page->head ? page : NULL;
}

/* Takes the frames of a fresh block into the map: `count` pages with one common reference count in the first one. */
struct page *lkpi_pages_claim(void *block, unsigned int order)
{
	unsigned long first = (unsigned long)block >> PAGE_SHIFT;
	unsigned long i, count = 1UL << order;
	struct page *head = page_slot(first);

	for (i = 0; i < count; i++) {
		if (!page_slot(first + i))
			return NULL;
	}
	for (i = 0; i < count; i++) {
		struct page *page = page_slot(first + i);

		*page = (struct page){ .virtual = page->virtual, .head = head, .order = order };
		page->refcount.counter = 1;
	}
	return head;
}

void lkpi_pages_forget(struct page *head)
{
	unsigned long first = page_to_pfn(head);
	unsigned long i, count = 1UL << head->order;

	for (i = 0; i < count; i++)
		page_slot(first + i)->head = NULL;
}
