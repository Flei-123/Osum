/* SPDX-License-Identifier: GPL-2.0-only
 * Shared declarations of t_gputri, the M7 measurement program (docs/GPU-PLAN.md section 16).
 */
#ifndef GPUTRI_H
#define GPUTRI_H

#include <stddef.h>
#include <stdint.h>

#ifndef TNAME
#define TNAME "gputri"
#endif
#include "t.h"

#define SIZE 256
#define SAMPLES 100
#define TOLERANCE 2

enum result { RESULT_PASS = 0, RESULT_FAIL = 1, RESULT_NO_DEVICE = 2, RESULT_SOFTWARE = 3 };

struct options {
    const char *node;
    int allow_software;
    int inject_fault;
};

/* Both APIs upload this as is (uniforms in GLES, push constants in Vulkan). */
struct scene {
    float position[3][4];
    float color[3][4];
};

extern const float clear_color[4];

void scene_fill(struct scene *scene, int inject_fault);
/* Compare SAMPLES points of an ARGB8888 buffer (row 0 = NDC y -1) with the CPU reference; prints one T line. */
int scene_check(const char *name, const void *pixels, uint32_t stride);

int is_software_renderer(const char *renderer);
/* Prints the kernel driver and PCI id behind a DRM node; returns -1 when the node cannot be read. */
int device_report(const char *node, int fd);
/* Read a dma-buf the way the compositor does: mmap of the descriptor. A GAP line, not a failure, when it cannot. */
int dmabuf_check(const char *name, int fd, size_t length, uint32_t offset, uint32_t stride);

int gl_run(const struct options *options);
int vk_run(const struct options *options);

#endif
