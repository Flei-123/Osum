/* SPDX-License-Identifier: GPL-2.0-only */
/* Where a mirrored screen lands on another mode. No kernel headers: tools/kmsfit compiles it on the host. */
#ifndef OSUM_KMSFIT_H
#define OSUM_KMSFIT_H
struct lkpi_kms_rect {
	unsigned int x, y, width, height;
};

/* The largest rectangle of the source's aspect ratio inside the target, centred. */
static inline struct lkpi_kms_rect lkpi_kms_fit(unsigned int src_w, unsigned int src_h, unsigned int w, unsigned int h)
{
	struct lkpi_kms_rect r = { 0, 0, w, h };

	if ((unsigned long long)src_w * h >= (unsigned long long)src_h * w)
		r.height = (unsigned int)((unsigned long long)src_h * w / src_w);
	else
		r.width = (unsigned int)((unsigned long long)src_w * h / src_h);
	r.x = (w - r.width) / 2;
	r.y = (h - r.height) / 2;
	return r;
}
#endif
