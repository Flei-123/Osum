// tools/vulkan/grids.h -- pictures made of small cells, one per combination of fixed-function state: every blend factor and function, every
//   comparison and operation of the stencil test on both sides of a triangle. Included by draw.c.

#define DEPTH_VERTEX 28 // depth.vert: three floats, then the color

// two triangles over everything; the second one turns the other way round when `mixed` is set
static Buf cover(float z, const float *c, int mixed)
{
    const float x[6] = { -1, 1, 1, -1, mixed ? -1 : 1, mixed ? 1 : -1 }, y[6] = { -1, -1, 1, -1, 1, 1 };
    float v[6][7];
    for (int i = 0; i < 6; i++) {
        v[i][0] = x[i]; v[i][1] = y[i]; v[i][2] = z;
        // colors change over the picture, so that no factor hides behind a constant
        for (int k = 0; k < 4; k++) v[i][3 + k] = c[k] * (k == 0 && x[i] > 0 ? 0.6f : k == 1 && y[i] > 0 ? 0.5f : 1.0f);
    }
    return mkvec(v, sizeof v, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
}

static PipeDesc grid_desc(Target *t, VkPipelineLayout lay)
{
    PipeDesc d = { "depth.vert", "tri.frag", t->fmt, t->depth.i ? VK_FORMAT_D32_SFLOAT : VK_FORMAT_UNDEFINED, 0, 0, 2, DEPTH_VERTEX, { VK_FORMAT_R32G32B32_SFLOAT, VK_FORMAT_R32G32B32A32_SFLOAT }, { 0, 12 }, lay };
    return d;
}

static void draw_cell(const PipeDesc *d, const Buf *vb, int x, int y, int w, int h)
{
    VkDeviceSize off = 0;
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, mkpipe(d));
    set_vp(0, 0, W, H, x, y, w, h);
    vkCmdBindVertexBuffers(cb, 0, 1, &vb->b, &off);
    vkCmdDraw(cb, 6, 1, 0, 0);
}

static void case_blends(void)
{
    enum { FACTORS = 15, FUNCTIONS = 4, EACH = 7 };
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0);
    VkDescriptorSetLayout dsl;
    PipeDesc d = grid_desc(&t, mklayout(0, 0, &dsl));
    const float ground[4] = { 0.9f, 0.7f, 0.3f, 0.6f }, paint[4] = { 0.5f, 0.8f, 0.9f, 0.35f };
    Buf below = cover(0.5f, ground, 0), above = cover(0.5f, paint, 0);
    Buf rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    begin();
    begin_pass(&t, 0.0f, 0.0f, 0.0f, 1.0f);
    draw_cell(&d, &below, 0, 0, W, H);
    for (int i = 0; i < FACTORS * FACTORS + FUNCTIONS * EACH; i++) {
        int src = i % FACTORS, dst = i / FACTORS, how = VK_BLEND_OP_ADD;
        if (i >= FACTORS * FACTORS) {
            int k = i - FACTORS * FACTORS;
            how = 1 + k / EACH; src = 3 + k % EACH; dst = 2 + k % EACH;
        }
        VkPipelineColorBlendAttachmentState mix = { .blendEnable = 1, .srcColorBlendFactor = src, .dstColorBlendFactor = dst, .colorBlendOp = how,
            .srcAlphaBlendFactor = dst, .dstAlphaBlendFactor = src, .alphaBlendOp = how, .colorWriteMask = 15 };
        d.mix = &mix;
        draw_cell(&d, &above, i % 16 * 4, i / 16 * 3, 4, 3);
    }
    finish(&t, "blends", &rb);
}

// the stencil becomes visible: every bit that is set adds its share to red (low half) or green (high half)
static void show_stencil(PipeDesc d)
{
    const VkPipelineColorBlendAttachmentState add = { .blendEnable = 1, .srcColorBlendFactor = VK_BLEND_FACTOR_ONE, .dstColorBlendFactor = VK_BLEND_FACTOR_ONE,
        .srcAlphaBlendFactor = VK_BLEND_FACTOR_ZERO, .dstAlphaBlendFactor = VK_BLEND_FACTOR_ONE, .colorWriteMask = 15 };
    d.mix = &add;
    for (int bit = 0; bit < 8; bit++) {
        float share[4] = { 0, 0, 0, 0 };
        share[bit / 4] = 0.0625f * (float)(1 << (bit % 4));
        float even[6][7];
        for (int i = 0; i < 6; i++) {
            const float x[6] = { -1, 1, 1, -1, 1, -1 }, y[6] = { -1, -1, 1, -1, 1, 1 };
            even[i][0] = x[i]; even[i][1] = y[i]; even[i][2] = 0;
            memcpy(&even[i][3], share, 16);
        }
        Buf vb = mkvec(even, sizeof even, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
        d.sf = (VkStencilOpState){ .compareOp = VK_COMPARE_OP_EQUAL, .compareMask = 1u << bit, .reference = 1u << bit };
        d.sb = d.sf;
        draw_cell(&d, &vb, 0, 0, W, H);
    }
}

static VkStencilOpState side(int compare, int op, uint32_t reference)
{
    return (VkStencilOpState){ .failOp = op, .passOp = (op + 3) % 8, .depthFailOp = (op + 5) % 8, .compareOp = compare, .compareMask = 0x83, .writeMask = 0xF7, .reference = reference };
}

static void case_stencil_ops(void)
{
    enum { CELL_W = 8, CELL_H = 6 };
    const uint32_t start[4] = { 0, 1, 130, 255 };
    const float none[4] = { 0, 0, 0, 1 };
    g_sfmt = VK_FORMAT_S8_UINT;
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0); // Vulkan does not allow a separate depth image beside it
    VkDescriptorSetLayout dsl;
    PipeDesc d = grid_desc(&t, mklayout(0, 0, &dsl));
    d.stencil = 1;
    Buf flat = cover(0.5f, none, 0), mixed = cover(0.5f, none, 1);
    Buf rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    begin();
    begin_pass(&t, 0.0f, 0.0f, 0.0f, 1.0f);
    // four start values side by side in every cell
    for (int i = 0; i < W / 2; i++) {
        d.sf = (VkStencilOpState){ .passOp = VK_STENCIL_OP_REPLACE, .compareOp = VK_COMPARE_OP_ALWAYS, .compareMask = 255, .writeMask = 255, .reference = start[i % 4] };
        d.sb = d.sf;
        draw_cell(&d, &flat, i * 2, 0, 2, H);
    }
    for (int i = 0; i < 64; i++) {
        d.sf = side(i % 8, i / 8, 1);
        d.sb = side((i + 3) % 8, (i / 8 + 2) % 8, 130);
        draw_cell(&d, &mixed, i % 8 * CELL_W, i / 8 * CELL_H, CELL_W, CELL_H);
    }
    show_stencil(d);
    finish(&t, "stencil_ops", &rb);
    g_sfmt = VK_FORMAT_UNDEFINED;
}
