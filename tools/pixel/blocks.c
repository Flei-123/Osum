/* SPDX-License-Identifier: GPL-2.0-only
 * Compares the pixels of blocks.fi with what Mesa makes of the same blocks, and the numbers of the formats with isl: tool <file>
 * Built by tools/gpuref/tool.sh. Where Mesa keeps fewer bits of a number than the driver, both may differ by the last one of them.
 */
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "intel/isl/isl.h"
#include "util/format/u_format.h"
#include "util/half_float.h"
#include "util/texcompress_astc.h"

enum { MOST_PIXELS = 144, MOST_REPORTS = 6 };

struct head { uint32_t number, hardware, bytes, across, down, each, blocks, zero; };

/* families of two; the pixels of the sRGB variant are compared before the curve */
static const enum pipe_format formats[13][2] = {
    { PIPE_FORMAT_DXT1_RGB, PIPE_FORMAT_DXT1_RGB }, { PIPE_FORMAT_DXT1_RGBA, PIPE_FORMAT_DXT1_RGBA }, { PIPE_FORMAT_DXT3_RGBA, PIPE_FORMAT_DXT3_RGBA },
    { PIPE_FORMAT_DXT5_RGBA, PIPE_FORMAT_DXT5_RGBA }, { PIPE_FORMAT_RGTC1_UNORM, PIPE_FORMAT_RGTC1_SNORM }, { PIPE_FORMAT_RGTC2_UNORM, PIPE_FORMAT_RGTC2_SNORM },
    { PIPE_FORMAT_BPTC_RGB_UFLOAT, PIPE_FORMAT_BPTC_RGB_FLOAT }, { PIPE_FORMAT_BPTC_RGBA_UNORM, PIPE_FORMAT_BPTC_RGBA_UNORM },
    { PIPE_FORMAT_ETC2_RGB8, PIPE_FORMAT_ETC2_RGB8 }, { PIPE_FORMAT_ETC2_RGB8A1, PIPE_FORMAT_ETC2_RGB8A1 }, { PIPE_FORMAT_ETC2_RGBA8, PIPE_FORMAT_ETC2_RGBA8 },
    { PIPE_FORMAT_ETC2_R11_UNORM, PIPE_FORMAT_ETC2_R11_SNORM }, { PIPE_FORMAT_ETC2_RG11_UNORM, PIPE_FORMAT_ETC2_RG11_SNORM },
};

static bool is_astc(const struct head *h) { return h->number >= 157; }
static int family(const struct head *h) { return (h->number - 131) / 2; }
static int variant(const struct head *h) { return (h->number - 131) & 1; }

static enum pipe_format format_of(const struct head *h)
{
    if (!is_astc(h))
        return formats[family(h)][variant(h)];
    return (variant(h) ? PIPE_FORMAT_ASTC_4x4_SRGB : PIPE_FORMAT_ASTC_4x4) + (h->number - 157) / 2;
}

static void wanted(const struct head *h, const uint8_t *block, float out[MOST_PIXELS][4])
{
    int n = h->across * h->down;
    if (!is_astc(h)) {
        for (int i = 0; i < n; i++)
            util_format_fetch_rgba_func(format_of(h))(out[i], block, i % h->across, i / h->across);
        return;
    }
    uint8_t bytes[MOST_PIXELS * 4];
    _mesa_unpack_astc_2d_ldr(bytes, h->across * 4, block, 16, h->across, h->down, format_of(h));
    for (int i = 0; i < n; i++)
        for (int k = 0; k < 4; k++)
            out[i][k] = bytes[i * 4 + k] / 255.0f;
}

static float number_16(const struct head *h, uint16_t x)
{
    if (family(h) == 6)
        return _mesa_half_to_float(x);
    if (!is_astc(h) && variant(h))
        return MAX2((int16_t)x / 32767.0f, -1.0f);
    return is_astc(h) ? (x >> 8) / 255.0f : x / 65535.0f; /* Mesa keeps the upper half */
}

static void ours(const struct head *h, const uint8_t *pixels, float out[MOST_PIXELS][4])
{
    bool narrow = h->each == 4 && (family(h) < 4 || (family(h) >= 7 && family(h) <= 10) || is_astc(h));
    for (uint32_t i = 0; i < h->across * h->down; i++) {
        const uint8_t *p = pixels + i * h->each;
        out[i][1] = out[i][2] = 0;
        out[i][3] = 1;
        for (uint32_t k = 0; k < h->each / (narrow ? 1 : 2); k++)
            out[i][k] = narrow ? p[k] / 255.0f : number_16(h, p[2 * k] | p[2 * k + 1] << 8);
    }
}

static bool equal(const struct head *h, const float *a, const float *b)
{
    bool rough = family(h) == 4 || family(h) == 5;
    for (int k = 0; k < 4; k++)
        if (!(fabsf(a[k] - b[k]) <= (rough ? 1.5f / 127 : 0.0001f)) && !(isnan(a[k]) && isnan(b[k])) && a[k] != b[k])
            return false;
    return true;
}

static bool layout(const struct head *h)
{
    const struct isl_format_layout *l = isl_format_get_layout(h->hardware);
    bool is_curved = l->colorspace == ISL_COLORSPACE_SRGB, curve = variant(h) && (is_astc(h) || family(h) < 4 || (family(h) >= 7 && family(h) <= 10));
    bool fine = l->bpb == h->bytes * 8 && l->bw == h->across && l->bh == h->down && is_curved == curve && h->hardware == isl_format_for_pipe_format(
        is_astc(h) || !curve ? format_of(h) : util_format_srgb(format_of(h)));
    if (!fine)
        printf("FAIL  VkFormat %u is %s for the hardware\n", h->number, isl_format_get_name(h->hardware));
    return fine;
}

/* Mesa unpacks ETC2 elsewhere; those are checked by dEQP (gate gles) */
static bool is_known(const struct head *h) { return is_astc(h) || util_format_fetch_rgba_func(format_of(h)); }

static int check(const struct head *h, const uint8_t *at)
{
    int wrong = 0;
    if (!is_known(h))
        return 0;
    for (uint32_t b = 0; b < h->blocks; b++) {
        float a[MOST_PIXELS][4], w[MOST_PIXELS][4];
        ours(h, at + 16, a);
        wanted(h, at, w);
        for (uint32_t i = 0; i < h->across * h->down; i++) {
            if (equal(h, a[i], w[i]))
                continue;
            if (wrong++ < MOST_REPORTS)
                printf("VkFormat %u block %016llx %016llx pixel %u: %g %g %g %g, Mesa %g %g %g %g\n", h->number, *(const unsigned long long *)at,
                       ((const unsigned long long *)at)[1], i, a[i][0], a[i][1], a[i][2], a[i][3], w[i][0], w[i][1], w[i][2], w[i][3]);
            break;
        }
        at += 16 + h->across * h->down * h->each;
    }
    if (wrong)
        printf("FAIL  VkFormat %u: %d of %u blocks\n", h->number, wrong, h->blocks);
    return wrong;
}

int main(int argc, char **argv)
{
    static uint8_t all[64 << 20];
    FILE *f = argc > 1 ? fopen(argv[1], "rb") : NULL;
    if (!f)
        return 2;
    size_t n = fread(all, 1, sizeof all, f), at = 0;
    int bad = 0, blocks = 0;
    while (at + sizeof(struct head) <= n) {
        struct head h;
        memcpy(&h, all + at, sizeof h);
        at += sizeof h;
        bad += !layout(&h) + check(&h, all + at);
        blocks += is_known(&h) ? h.blocks : 0;
        at += (size_t)h.blocks * (16 + h.across * h.down * h.each);
    }
    printf("%s  %d blocks of compressed pixels, %d wrong\n", bad ? "FAIL" : "OK  ", blocks, bad);
    return bad || !blocks;
}
