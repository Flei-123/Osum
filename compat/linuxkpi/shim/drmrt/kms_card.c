// SPDX-License-Identifier: GPL-2.0-only
// Test card shown until the kernel's first frame, and what stays when nothing paints: a wrong channel order, pitch or offset is
// visible at once.
#include <osum/kmsheads.h>

#define BORDER 8U
#define COLOR_TL 0x00FF0000U
#define COLOR_TR 0x0000FF00U
#define COLOR_BL 0x000000FFU
#define COLOR_BR 0x00FFFFFFU
#define COLOR_BORDER 0x00FFFF00U

static u32 card_color(u32 width, u32 height, u32 x, u32 y)
{
	if (x < BORDER || y < BORDER || x >= width - BORDER || y >= height - BORDER)
		return COLOR_BORDER;
	if (y < height / 2)
		return x < width / 2 ? COLOR_TL : COLOR_TR;
	return x < width / 2 ? COLOR_BL : COLOR_BR;
}

void lkpi_kms_paint_card(u8 *base, u32 pitch, u32 width, u32 height)
{
	u32 x, y;

	for (y = 0; y < height; y++) {
		volatile u32 *row = (volatile u32 *)(base + y * pitch);

		for (x = 0; x < width; x++)
			row[x] = card_color(width, height, x, y);
	}
}
