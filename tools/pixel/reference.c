/* SPDX-License-Identifier: GPL-2.0-only
 * Compares the records of layouts.fi with what isl, Mesa's library for image layouts, makes of the same images: reference <file>
 * Built by reference.sh inside the reference root.
 *
 * Record, 64 words. Word 0 is the kind, words from 32 on are the answer of this driver.
 *   0 format:  1 VkFormat, 2 hardware number, 3 VkFormatProperties -> bytes, kind, bits[4], shift[4], swapped
 *   1 place:   1 chip, 2.. image, 13 level, 14 slice, 15 stencil?  -> x, y
 *   2 surface: 1 chip, 2.. image, 15 levels, 16 slices, 17 target?, 18..21 channels, 22 MOCS, 23 red and blue swapped? -> RENDER_SURFACE_STATE
 *   3 depth:   1 chip, 2.. depth image, 15.. stencil image, 28 has depth, 29 has stencil, 30 MOCS, 31 slices -> both commands
 *   4 notes:   1 chip, 2.. image, 15 depth?, 16 MOCS, 17..20 value of the last clear -> pitch and size of the notes, then the words of 2 or 3
 *   5 samples: four per pixel. 1 chip, 2.. image, 15 target?, 16 MOCS, 17 has notes, 18 red and blue swapped? -> pitch and size of the notes, then the words of 2;
 *              or 2.. depth image, 15.. stencil image, 28 has notes, 29 31 size of the woven picture (0 = a color), 30 MOCS -> ... words of 3
 * Image: format, kind, width, height, slices, levels, rows per slice, alignment x and y, pitch, tile mode, first level, first slice
 */
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include "intel/dev/intel_device_info.h"
#include "intel/isl/isl.h"

enum { WORDS = 64, OUT = 32, STATE_WORDS = 16, MOST_REPORTS = 12, KINDS = 6 };
static const uint64_t COLOR_AT = 0x1234560000, STENCIL_AT = 0x2345670000, NOTES_AT = 0x3456780000;
static struct isl_device devices[2];
static int checked[KINDS], wrong[KINDS];

static const struct isl_device *device(uint32_t id)
{
    static struct intel_device_info infos[2];
    static uint32_t ids[2];
    for (int i = 0; i < 2; i++) {
        if (ids[i] == id)
            return &devices[i];
        if (!ids[i]) {
            ids[i] = id;
            intel_get_device_info_from_pci_id(id, &infos[i]);
            isl_device_init(&devices[i], &infos[i]);
            return &devices[i];
        }
    }
    return NULL;
}

static enum isl_tiling tiling(uint32_t mode) { return mode == 0 ? ISL_TILING_LINEAR : mode == 1 ? ISL_TILING_W : ISL_TILING_Y0; }

/* a volume in tiles only works when every slice starts on a new row of tiles */
static bool is_allowed(const struct isl_surf *s, uint32_t distance)
{
    struct isl_tile_info tile;
    isl_surf_get_tile_info(s, &tile);
    return s->dim != ISL_SURF_DIM_3D || s->logical_level0_px.depth == 1 || s->tiling == ISL_TILING_LINEAR || distance % tile.logical_extent_el.height == 0;
}

/* the distances are ours, everything else is what isl derives from the image */
static struct isl_surf many_surf(const struct isl_device *dev, const uint32_t *w, isl_surf_usage_flags_t usage, uint32_t samples)
{
    struct isl_surf s;
    bool volume = w[1] == 2;
    if (w[1] == 3)
        usage |= ISL_SURF_USAGE_CUBE_BIT;
    const struct isl_surf_init_info info = {
        .dim = volume ? ISL_SURF_DIM_3D : ISL_SURF_DIM_2D, .format = w[0], .width = w[2], .height = w[3], .depth = volume ? w[4] : 1,
        .array_len = volume ? 1 : w[4], .levels = w[5], .samples = samples, .usage = usage, .tiling_flags = 1u << tiling(w[10]),
    };
    if (!isl_surf_init_s(dev, &s, &info))
        printf("isl refuses format %u %ux%u\n", w[0], w[2], w[3]);
    if (!is_allowed(&s, w[6]))
        printf("slices of a volume %u rows apart, in the middle of a tile\n", w[6]), wrong[1]++;
    s.array_pitch_el_rows = w[6];
    s.image_alignment_el.width = w[7];
    s.image_alignment_el.height = w[8];
    s.row_pitch_B = w[9];
    return s;
}

static struct isl_surf surf(const struct isl_device *dev, const uint32_t *w, isl_surf_usage_flags_t usage) { return many_surf(dev, w, usage, 1); }

static bool differ(const uint32_t *w, const uint32_t *want, int n)
{
    if (!memcmp(w + OUT, want, n * 4))
        return false;
    if (wrong[w[0]] < MOST_REPORTS) {
        printf("kind %u:", w[0]);
        for (int i = 1; i < OUT; i++)
            printf(" %u", w[i]);
        for (int i = 0; i < n; i++)
            if (w[OUT + i] != want[i])
                printf("\n    word %d is %08x, isl says %08x", i, w[OUT + i], want[i]);
        printf("\n");
    }
    return true;
}

static uint32_t kind_of(const struct isl_format_layout *f)
{
    if (f->colorspace == ISL_COLORSPACE_SRGB)
        return 7;
    switch (f->channels.r.type) {
    case ISL_UNORM: return 0;
    case ISL_SNORM: return 1;
    case ISL_USCALED: return 2;
    case ISL_SSCALED: return 3;
    case ISL_UINT: return 4;
    case ISL_SINT: return 5;
    case ISL_UFLOAT:
        if (f->format == ISL_FORMAT_R9G9B9E5_SHAREDEXP)
            return 8;
        return 6;
    default: return 6;
    }
}

/* a feature the driver offers although one of the chips lacks it */
static bool promises_too_much(const uint32_t *w)
{
    static const uint32_t chips[2] = { 0x5916, 0x9A49 };
    bool bad = false;
    for (int i = 0; i < 2; i++) {
        const struct intel_device_info *info = device(chips[i])->info;
        uint32_t can = isl_format_supports_sampling(info, w[2]) * 0x1 | isl_format_supports_filtering(info, w[2]) * 0x1000 |
                       isl_format_supports_rendering(info, w[2]) * 0x80 | isl_format_supports_alpha_blending(info, w[2]) * 0x100 |
                       isl_format_supports_vertex_fetch(info, w[2]) * 0x40;
        uint32_t missing = (w[4] | w[5]) & 0x11C1 & ~can;
        if (missing)
            printf("VkFormat %u (%s) has no feature %x on Gen%d\n", w[1], isl_format_get_name(w[2]), missing, info->ver);
        bad |= missing != 0;
    }
    return bad;
}

static bool format(const uint32_t *w)
{
    const struct isl_format_layout *f = isl_format_get_layout(w[2]);
    uint32_t want[11] = { f->bpb / 8, kind_of(f) };
    for (int k = 0; k < 4; k++) {
        want[2 + k] = f->channels_array[k].bits;
        want[6 + k] = want[2 + k] ? f->channels_array[k].start_bit : 0;
    }
    want[10] = w[OUT + 10];
    /* the hardware has no format for this order of red and blue, the driver swaps them itself */
    if (w[OUT + 10]) {
        uint32_t red = want[6];
        want[6] = want[8];
        want[8] = red;
    }
    /* formats that are only for vertices have mistakes in isl's table, for example 6 bits instead of 16 */
    bool shown = isl_format_supports_sampling(device(0x9A49)->info, w[2]);
    return (shown && differ(w, want, 11)) | promises_too_much(w);
}

static bool place(const uint32_t *w)
{
    struct isl_surf s = surf(device(w[1]), w + 2, w[15] ? ISL_SURF_USAGE_STENCIL_BIT : ISL_SURF_USAGE_TEXTURE_BIT);
    uint32_t want[2], z, array;
    bool volume = w[3] == 2;
    isl_surf_get_image_offset_el(&s, w[13], volume ? 0 : w[14], volume ? w[14] : 0, &want[0], &want[1], &z, &array);
    return differ(w, want, 2);
}

static enum isl_channel_select channel(uint32_t from, bool swapped)
{
    if (swapped && (from == 0 || from == 2))
        from = 2 - from;
    return from < 4 ? ISL_CHANNEL_SELECT_RED + from : from - 4;
}

static bool surface(const uint32_t *w)
{
    const struct isl_device *dev = device(w[1]);
    isl_surf_usage_flags_t usage = w[17] ? ISL_SURF_USAGE_RENDER_TARGET_BIT : ISL_SURF_USAGE_TEXTURE_BIT;
    struct isl_surf s = surf(dev, w + 2, usage);
    struct isl_view view = { .usage = usage | (w[3] == 3 ? ISL_SURF_USAGE_CUBE_BIT : 0), .format = w[2], .base_level = w[13], .levels = w[15],
                             .base_array_layer = w[14], .array_len = w[16], .swizzle = ISL_SWIZZLE_IDENTITY };
    if (!w[17])
        view.swizzle = (struct isl_swizzle){ .r = channel(w[18], w[23]), .g = channel(w[19], w[23]), .b = channel(w[20], w[23]), .a = channel(w[21], w[23]) };
    uint32_t want[STATE_WORDS] = { 0 };
    isl_surf_fill_state(dev, want, .surf = &s, .view = &view, .address = COLOR_AT, .mocs = w[22]);
    return differ(w, want, STATE_WORDS);
}

static bool depth(const uint32_t *w)
{
    const struct isl_device *dev = device(w[1]);
    struct isl_surf d, e;
    const uint32_t *shown = w[28] ? w + 2 : w + 15;
    struct isl_view view = { .usage = ISL_SURF_USAGE_DEPTH_BIT, .format = shown[0], .base_level = shown[11], .levels = 1, .base_array_layer = shown[12],
                             .array_len = w[31], .swizzle = ISL_SWIZZLE_IDENTITY };
    struct isl_depth_stencil_hiz_emit_info info = { .view = &view, .mocs = w[30] };
    if (w[28]) {
        d = surf(dev, w + 2, ISL_SURF_USAGE_DEPTH_BIT);
        info.depth_surf = &d;
        info.depth_address = COLOR_AT;
    }
    if (w[29]) {
        e = surf(dev, w + 15, ISL_SURF_USAGE_STENCIL_BIT);
        view.usage |= ISL_SURF_USAGE_STENCIL_BIT;
        info.stencil_surf = &e;
        info.stencil_address = STENCIL_AT;
    }
    uint32_t want[64] = { 0 };
    isl_emit_depth_stencil_hiz_s(dev, want, &info);
    return differ(w, want, dev->info->ver == 12 ? 16 : 13);
}

/* pitch and size of the notes beside an image, then the image with them */
static bool notes(const uint32_t *w)
{
    const struct isl_device *dev = device(w[1]);
    bool deep = w[15];
    isl_surf_usage_flags_t usage = deep ? ISL_SURF_USAGE_DEPTH_BIT : ISL_SURF_USAGE_RENDER_TARGET_BIT;
    struct isl_surf s = surf(dev, w + 2, usage), aux;
    if (!(deep ? isl_surf_get_hiz_surf(dev, &s, &aux) : isl_surf_get_ccs_surf(dev, &s, &aux, 0)))
        return printf("isl has no notes for %ux%u\n", w[4], w[5]), true;
    struct isl_view view = { .usage = usage, .format = w[2], .levels = 1, .array_len = 1, .swizzle = ISL_SWIZZLE_IDENTITY };
    uint32_t want[64] = { aux.row_pitch_B, aux.size_B };
    if (deep) {
        float value;
        memcpy(&value, w + 17, 4);
        struct isl_depth_stencil_hiz_emit_info info = { .view = &view, .mocs = w[16], .depth_surf = &s, .depth_address = COLOR_AT, .hiz_surf = &aux,
                                                        .hiz_usage = ISL_AUX_USAGE_HIZ, .hiz_address = NOTES_AT, .depth_clear_value = value };
        isl_emit_depth_stencil_hiz_s(dev, want + 2, &info);
        return differ(w, want, 2 + 21);
    }
    union isl_color_value value;
    memcpy(&value, w + 17, sizeof value);
    isl_surf_fill_state(dev, want + 2, .surf = &s, .view = &view, .address = COLOR_AT, .mocs = w[16], .aux_surf = &aux, .aux_usage = ISL_AUX_USAGE_CCS_E,
                        .aux_address = NOTES_AT, .clear_color = value);
    return differ(w, want, 2 + STATE_WORDS);
}

static bool many_colors(const struct isl_device *dev, const uint32_t *w)
{
    isl_surf_usage_flags_t usage = w[15] ? ISL_SURF_USAGE_RENDER_TARGET_BIT : ISL_SURF_USAGE_TEXTURE_BIT;
    struct isl_surf s = many_surf(dev, w + 2, usage, 4), aux = { 0 };
    struct isl_view view = { .usage = usage, .format = w[2], .levels = 1, .base_array_layer = w[14], .array_len = 1, .swizzle = ISL_SWIZZLE_IDENTITY };
    if (!w[15])
        view.swizzle = (struct isl_swizzle){ .r = channel(0, w[18]), .g = channel(1, w[18]), .b = channel(2, w[18]), .a = channel(3, w[18]) };
    struct isl_surf_fill_state_info info = { .surf = &s, .view = &view, .address = COLOR_AT, .mocs = w[16] };
    if (w[17]) {
        if (!isl_surf_get_mcs_surf(dev, &s, &aux))
            return printf("isl has no notes for the samples of format %u\n", w[2]), true;
        info.aux_surf = &aux;
        info.aux_usage = ISL_AUX_USAGE_MCS;
        info.aux_address = NOTES_AT;
        info.clear_color = (union isl_color_value){ .f32 = { 0, 1, 0, 1 } };
    }
    uint32_t want[64] = { aux.row_pitch_B, aux.size_B };
    isl_surf_fill_state_s(dev, want + 2, &info);
    return differ(w, want, 2 + STATE_WORDS);
}

static bool many_depths(const struct isl_device *dev, const uint32_t *w)
{
    struct isl_surf d = many_surf(dev, w + 2, ISL_SURF_USAGE_DEPTH_BIT, 4), e = many_surf(dev, w + 15, ISL_SURF_USAGE_STENCIL_BIT, 4), aux = { 0 };
    if (d.phys_level0_sa.w != w[29] || d.phys_level0_sa.h != w[31])
        return printf("%u x %u woven is %u x %u, isl says %u x %u\n", w[4], w[5], w[29], w[31], d.phys_level0_sa.w, d.phys_level0_sa.h), true;
    struct isl_view view = { .usage = ISL_SURF_USAGE_DEPTH_BIT | ISL_SURF_USAGE_STENCIL_BIT, .format = w[2], .levels = 1, .base_array_layer = w[14],
                             .array_len = 1, .swizzle = ISL_SWIZZLE_IDENTITY };
    struct isl_depth_stencil_hiz_emit_info info = { .view = &view, .mocs = w[30], .depth_surf = &d, .depth_address = COLOR_AT, .stencil_surf = &e,
                                                    .stencil_address = STENCIL_AT };
    if (w[28]) {
        if (!isl_surf_get_hiz_surf(dev, &d, &aux))
            return printf("isl has no notes for this depth\n"), true;
        info.hiz_surf = &aux;
        info.hiz_usage = ISL_AUX_USAGE_HIZ;
        info.hiz_address = NOTES_AT;
        info.depth_clear_value = 0.25f;
    }
    uint32_t want[64] = { aux.row_pitch_B, aux.size_B };
    isl_emit_depth_stencil_hiz_s(dev, want + 2, &info);
    return differ(w, want, 2 + (dev->info->ver == 12 ? 16 : 21));
}

/* one layer with four samples per pixel */
static bool samples(const uint32_t *w)
{
    return w[29] ? many_depths(device(w[1]), w) : many_colors(device(w[1]), w);
}

int main(int argc, char **argv)
{
    static bool (*const check[KINDS])(const uint32_t *) = { format, place, surface, depth, notes, samples };
    static const char *const names[KINDS] = { "formats", "places of levels and slices", "surface states", "depth and stencil buffers", "images with notes", "images with four samples per pixel" };
    uint32_t w[WORDS];
    FILE *f = argc > 1 ? fopen(argv[1], "rb") : NULL;
    if (!f)
        return 1;
    setbuf(stdout, NULL);
    while (fread(w, 4, WORDS, f) == WORDS) {
        checked[w[0]]++;
        wrong[w[0]] += check[w[0]](w);
    }
    int rc = 0;
    for (int k = 0; k < KINDS; k++) {
        printf("%s  %d %s, %d differ from isl\n", wrong[k] || !checked[k] ? "FAIL" : "OK  ", checked[k], names[k], wrong[k]);
        rc |= wrong[k] || !checked[k];
    }
    return rc;
}
