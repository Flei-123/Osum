/* SPDX-License-Identifier: GPL-2.0-only
 * t_gputri [gl|vk] [--node PATH] [--allow-software] [--inject-fault]
 * Renders one triangle into a dma-buf with OpenGL ES and/or Vulkan and compares it with the CPU reference.
 * Exit: 0 pass, 1 a check failed, 2 no device or API, 3 a software renderer would have been measured.
 */
#include <stdio.h>
#include <string.h>
#include "gputri.h"

#define DEFAULT_NODE "/dev/dri/renderD128"

struct api {
    const char *name;
    int (*run)(const struct options *options);
};

static const struct api apis[] = {
#ifndef GPUTRI_NO_GL
    { "gl", gl_run },
#endif
    { "vk", vk_run },
};

static int usage(void)
{
    fprintf(stderr, "usage: t_gputri [gl|vk] [--node PATH] [--allow-software] [--inject-fault]\n");
    return RESULT_NO_DEVICE;
}

int main(int argc, char **argv)
{
    struct options options = { .node = DEFAULT_NODE };
    const char *only = NULL;
    int worst = RESULT_PASS, ran = 0;

    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--allow-software"))
            options.allow_software = 1;
        else if (!strcmp(argv[i], "--inject-fault"))
            options.inject_fault = 1;
        else if (!strcmp(argv[i], "--node") && i + 1 < argc)
            options.node = argv[++i];
        else if (argv[i][0] != '-' && !only)
            only = argv[i];
        else
            return usage();
    }
    for (size_t i = 0; i < sizeof apis / sizeof *apis; i++) {
        if (only && strcmp(only, apis[i].name))
            continue;
        int result = apis[i].run(&options);
        worst = result > worst ? result : worst;
        ran++;
    }
    return ran ? worst : usage();
}
