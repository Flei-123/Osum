// SPDX-License-Identifier: GPL-2.0-only
#include <osum/kmsfit.h>
#include <stdio.h>

static int failed;

static void expect(unsigned int w, unsigned int h, struct lkpi_kms_rect want, const char *name)
{
	struct lkpi_kms_rect got = lkpi_kms_fit(2496, 1664, w, h);
	int ok = got.x == want.x && got.y == want.y && got.width == want.width && got.height == want.height;

	printf("%s %s: %ux%u at %u,%u\n", ok ? "OK" : "FAIL", name, got.width, got.height, got.x, got.y);
	failed |= !ok;
}

/* The source is the Surface Laptop 4 panel (3:2). */
int main(void)
{
	expect(1920, 1080, (struct lkpi_kms_rect){ 150, 0, 1620, 1080 }, "16:9 gets side bars");
	expect(1280, 1024, (struct lkpi_kms_rect){ 0, 85, 1280, 853 }, "5:4 gets top and bottom bars");
	expect(2496, 1664, (struct lkpi_kms_rect){ 0, 0, 2496, 1664 }, "same size is not scaled");
	expect(3840, 2160, (struct lkpi_kms_rect){ 300, 0, 3240, 2160 }, "4K scales up");
	return failed;
}
