/* SPDX-License-Identifier: GPL-2.0-only
 * The triangle and its CPU reference.
 */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "gputri.h"

/* Rasterization rules differ between devices on edge pixels: samples keep this distance to every edge. */
#define EDGE_MARGIN_PIXELS 2.0f
/* More inside than outside points: the interpolated colours are what a broken pipeline gets wrong. */
#define INSIDE_SAMPLES 60
#define INJECTED_COLOR_ERROR 0.25f

const float clear_color[4] = { 0.1f, 0.2f, 0.3f, 1.0f };

static const float vertex_position[3][2] = { { -0.8f, -0.7f }, { 0.85f, -0.55f }, { -0.05f, 0.8f } };
static const float vertex_color[3][3] = { { 1.0f, 0.0f, 0.0f }, { 0.0f, 1.0f, 0.0f }, { 0.0f, 0.0f, 1.0f } };

void scene_fill(struct scene *scene, int inject_fault)
{
    memset(scene, 0, sizeof *scene);
    for (int i = 0; i < 3; i++) {
        memcpy(scene->position[i], vertex_position[i], sizeof vertex_position[i]);
        memcpy(scene->color[i], vertex_color[i], sizeof vertex_color[i]);
        scene->color[i][3] = 1.0f;
    }
    if (inject_fault)
        scene->color[0][1] += INJECTED_COLOR_ERROR;
}

static float edge(const float *a, const float *b, float x, float y)
{
    return (b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0]);
}

/* Barycentric weights of a point; returns the distance (in pixels) to the nearest edge line. */
static float weights(float x, float y, float *w)
{
    float area = edge(vertex_position[0], vertex_position[1], vertex_position[2][0], vertex_position[2][1]);
    float nearest = SIZE;

    for (int i = 0; i < 3; i++) {
        const float *a = vertex_position[(i + 1) % 3];
        const float *b = vertex_position[(i + 2) % 3];
        float e = edge(a, b, x, y);
        float length = hypotf(b[0] - a[0], b[1] - a[1]);
        float distance = fabsf(e) / length * (SIZE / 2.0f);

        w[i] = e / area;
        if (distance < nearest)
            nearest = distance;
    }
    return nearest;
}

static void expected_rgba(const float *w, int inside, int *out)
{
    for (int c = 0; c < 4; c++) {
        float v = clear_color[c];
        if (inside)
            v = c == 3 ? 1.0f : w[0] * vertex_color[0][c] + w[1] * vertex_color[1][c] + w[2] * vertex_color[2][c];
        out[c] = (int)lroundf(v * 255.0f);
    }
}

static void describe_mismatch(const char *name, const void *pixels, uint32_t stride, int x, int y, const int *want)
{
    const uint8_t *p = (const uint8_t *)pixels + (size_t)y * stride + (size_t)x * 4;

    printf("  %s first mismatch at %d,%d: got rgba %d %d %d %d want %d %d %d %d\n", name, x, y, p[2], p[1], p[0], p[3],
           want[0], want[1], want[2], want[3]);
    fflush(stdout);
}

static int pixel_difference(const void *pixels, uint32_t stride, int x, int y, const int *want)
{
    const uint8_t *p = (const uint8_t *)pixels + (size_t)y * stride + (size_t)x * 4;
    const int got[4] = { p[2], p[1], p[0], p[3] };
    int worst = 0;

    for (int c = 0; c < 4; c++) {
        int d = abs(got[c] - want[c]);
        if (d > worst)
            worst = d;
    }
    return worst;
}

int scene_check(const char *name, const void *pixels, uint32_t stride)
{
    uint32_t seed = 0x6F7269u;
    int inside_left = INSIDE_SAMPLES, outside_left = SAMPLES - INSIDE_SAMPLES;
    int good = 0, worst = 0;

    while (inside_left + outside_left > 0) {
        float w[3];
        int want[4];

        seed = seed * 1664525u + 1013904223u;
        int x = (seed >> 8) % SIZE;
        int y = (seed >> 20) % SIZE;
        if (weights((x + 0.5f) / SIZE * 2 - 1, (y + 0.5f) / SIZE * 2 - 1, w) < EDGE_MARGIN_PIXELS)
            continue;
        int inside = w[0] > 0 && w[1] > 0 && w[2] > 0;
        int *left = inside ? &inside_left : &outside_left;
        if (*left == 0)
            continue;
        (*left)--;
        expected_rgba(w, inside, want);
        int d = pixel_difference(pixels, stride, x, y, want);
        if (d > TOLERANCE && worst <= TOLERANCE)
            describe_mismatch(name, pixels, stride, x, y, want);
        good += d <= TOLERANCE;
        worst = d > worst ? d : worst;
    }
    if (good == SAMPLES)
        PASS(name, "%d/%d max_diff=%d", good, SAMPLES, worst);
    else
        FAIL(name, "%d/%d max_diff=%d", good, SAMPLES, worst);
    return good == SAMPLES ? RESULT_PASS : RESULT_FAIL;
}
