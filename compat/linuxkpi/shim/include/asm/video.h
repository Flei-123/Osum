/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_ASM_VIDEO_H
#define LKPI_ASM_VIDEO_H
#include <linux/types.h>
#include <linux/mm.h>
struct device;
/* x86 asm/video.h: framebuffer mappings and the "boot display" test fbdev code asks. */
pgprot_t pgprot_framebuffer(pgprot_t prot, unsigned long vm_start, unsigned long vm_end, unsigned long offset);
#define pgprot_framebuffer pgprot_framebuffer
bool video_is_primary_device(struct device *dev);
#define video_is_primary_device video_is_primary_device
#if __has_include(<asm-generic/video.h>)
#include <asm-generic/video.h>
#endif
#endif
