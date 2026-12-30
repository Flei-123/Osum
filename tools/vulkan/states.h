// tools/vulkan/states.h -- pictures of what Vulkan 1.0 to 1.3 lets a command decide: every dynamic state, points and lines, draws whose numbers
//   stand in a buffer, secondary command buffers, copies between images, arrays of buffers. Included by draw.c.

static const VkDynamicState DYNAMIC[] = { VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR, VK_DYNAMIC_STATE_DEPTH_BIAS, VK_DYNAMIC_STATE_BLEND_CONSTANTS,
    VK_DYNAMIC_STATE_STENCIL_COMPARE_MASK, VK_DYNAMIC_STATE_STENCIL_WRITE_MASK, VK_DYNAMIC_STATE_STENCIL_REFERENCE, VK_DYNAMIC_STATE_CULL_MODE, VK_DYNAMIC_STATE_FRONT_FACE,
    VK_DYNAMIC_STATE_PRIMITIVE_TOPOLOGY, VK_DYNAMIC_STATE_VERTEX_INPUT_BINDING_STRIDE, VK_DYNAMIC_STATE_DEPTH_TEST_ENABLE, VK_DYNAMIC_STATE_DEPTH_WRITE_ENABLE,
    VK_DYNAMIC_STATE_DEPTH_COMPARE_OP, VK_DYNAMIC_STATE_STENCIL_TEST_ENABLE, VK_DYNAMIC_STATE_STENCIL_OP, VK_DYNAMIC_STATE_RASTERIZER_DISCARD_ENABLE,
    VK_DYNAMIC_STATE_DEPTH_BIAS_ENABLE, VK_DYNAMIC_STATE_PRIMITIVE_RESTART_ENABLE };

typedef struct {
    int cull, face, topology, restart, depth_test, depth_write, depth_compare, bias, discard, stencil;
    float constant, slope;
} Chosen;

static const Chosen PLAIN = { .topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST, .depth_test = 1, .depth_write = 1, .depth_compare = VK_COMPARE_OP_ALWAYS };

static void choose(const Chosen *c)
{
    vkCmdSetCullMode(cb, c->cull);
    vkCmdSetFrontFace(cb, c->face);
    vkCmdSetPrimitiveTopology(cb, c->topology);
    vkCmdSetPrimitiveRestartEnable(cb, c->restart);
    vkCmdSetDepthTestEnable(cb, c->depth_test);
    vkCmdSetDepthWriteEnable(cb, c->depth_write);
    vkCmdSetDepthCompareOp(cb, c->depth_compare);
    vkCmdSetDepthBiasEnable(cb, c->bias);
    vkCmdSetDepthBias(cb, c->constant, 0.0f, c->slope);
    vkCmdSetRasterizerDiscardEnable(cb, c->discard);
    vkCmdSetStencilTestEnable(cb, c->stencil);
}

static void choose_side(int faces, VkStencilOpState s)
{
    vkCmdSetStencilOp(cb, faces, s.failOp, s.passOp, s.depthFailOp, s.compareOp);
    vkCmdSetStencilCompareMask(cb, faces, s.compareMask);
    vkCmdSetStencilWriteMask(cb, faces, s.writeMask);
    vkCmdSetStencilReference(cb, faces, s.reference);
}

// The fixed state of the pipeline is wrong on purpose wherever a command has the say.
static PipeDesc misleading_desc(Target *t, VkPipelineLayout lay)
{
    PipeDesc d = grid_desc(t, lay);
    d.stride = 4;
    d.cull = VK_CULL_MODE_FRONT_AND_BACK;
    d.depth_test = 1;
    d.dopx = 1 + VK_COMPARE_OP_NEVER;
    d.dynamic = 1;
    return d;
}

static void bind_corners(const Buf *vertices)
{
    VkDeviceSize off = 0, stride = DEPTH_VERTEX;
    vkCmdBindVertexBuffers2(cb, 0, 1, &vertices->b, &off, 0, &stride);
}

// five corners: a slanted square and its middle; z runs from left to right
static Buf corners(float left, float right, const float *color)
{
    const float x[5] = { -1, -1, 1, 1, 0 }, y[5] = { -1, 1, -1, 1, 0 };
    float v[5][7];
    for (int i = 0; i < 5; i++) {
        v[i][0] = x[i]; v[i][1] = y[i]; v[i][2] = left + (right - left) * (x[i] + 1) / 2;
        for (int k = 0; k < 4; k++) v[i][3 + k] = color[k] * (k == 0 && y[i] > 0 ? 0.7f : 1.0f);
    }
    return mkvec(v, sizeof v, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
}

enum { WHOLE = 0, WHOLE_N = 6, CUT = 6, CUT_N = 8, FANNED = 14, FANNED_N = 5 };
static const uint16_t ORDERS[] = { 0, 2, 1, 1, 2, 3,  0, 2, 4, 0xFFFF, 0xFFFF, 1, 4, 3,  4, 0, 2, 3, 1 };

static void draw_order(int topology)
{
    if (topology == VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST) vkCmdDrawIndexed(cb, WHOLE_N, 1, WHOLE, 0, 0);
    if (topology == VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP) vkCmdDrawIndexed(cb, CUT_N, 1, CUT, 0, 0);
    if (topology == VK_PRIMITIVE_TOPOLOGY_TRIANGLE_FAN) vkCmdDrawIndexed(cb, FANNED_N, 1, FANNED, 0, 0);
}

// Cells of three layers: a slanted one, one that differs from cell to cell, and one that shows whether the second wrote its depth.
static void case_dynamic(void)
{
    enum { CELL = 8 };
    const float low[4] = { 0.9f, 0.2f, 0.1f, 1 }, mid[4] = { 0.2f, 0.9f, 0.3f, 1 }, high[4] = { 0.3f, 0.2f, 0.8f, 1 };
    const VkPipelineColorBlendAttachmentState mix = { .blendEnable = 1, .srcColorBlendFactor = VK_BLEND_FACTOR_CONSTANT_COLOR, .dstColorBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_CONSTANT_ALPHA,
        .srcAlphaBlendFactor = VK_BLEND_FACTOR_ONE, .colorWriteMask = 15 };
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 1);
    VkDescriptorSetLayout dsl;
    PipeDesc d = misleading_desc(&t, mklayout(0, 0, &dsl));
    d.mix = &mix;
    VkPipeline pipe = mkpipe(&d);
    check("pipeline dynamic", pipe != 0);
    Buf slanted = corners(0.3f, 0.7f, low), same = corners(0.32f, 0.72f, mid), flat = corners(0.53f, 0.53f, high);
    Buf ib = mkvec(ORDERS, sizeof ORDERS, VK_BUFFER_USAGE_INDEX_BUFFER_BIT), rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    begin();
    begin_pass(&t, 0.0f, 0.0f, 0.0f, 1.0f);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, pipe);
    vkCmdBindIndexBuffer(cb, ib.b, 0, VK_INDEX_TYPE_UINT16);
    for (int i = 0; i < W / CELL * (H / CELL); i++) {
        const float share[4] = { 0.5f + 0.06f * (float)(i % 8), 0.9f, 0.7f, i % 5 ? 1.0f : 0.5f };
        Chosen c = PLAIN;
        set_vp(i % (W / CELL) * CELL, i / (W / CELL) * CELL, CELL, CELL, 0, 0, W, H);
        vkCmdSetBlendConstants(cb, share);
        choose(&c);
        choose_side(VK_STENCIL_FACE_FRONT_AND_BACK, (VkStencilOpState){ .compareOp = VK_COMPARE_OP_ALWAYS });
        bind_corners(&slanted);
        draw_order(c.topology);
        c = (Chosen){ .cull = i % 7 % 4, .face = i / 3 % 2, .topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST + i % 3, .restart = 1, .depth_test = i % 11 != 0, .depth_write = i % 4 != 1,
            .depth_compare = (i * 5 + i / 8) % 8, .bias = i % 3 != 0, .discard = i % 13 == 5, .constant = i % 2 ? -900000.0f : 0.0f, .slope = i % 2 ? 0.0f : -1.0f };
        choose(&c);
        bind_corners(&same);
        draw_order(c.topology);
        c = PLAIN;
        c.depth_compare = VK_COMPARE_OP_LESS;
        choose(&c);
        bind_corners(&flat);
        draw_order(c.topology);
    }
    finish(&t, "dynamic", &rb);
}

static void case_dynamic_stencil(void)
{
    enum { CELL = 8 };
    const float none[4] = { 0, 0, 0, 1 };
    g_sfmt = VK_FORMAT_S8_UINT;
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0);
    VkDescriptorSetLayout dsl;
    VkPipelineLayout lay = mklayout(0, 0, &dsl);
    PipeDesc d = misleading_desc(&t, lay), show = grid_desc(&t, lay);
    d.depth_test = 0;
    d.stencil = show.stencil = 1;
    Buf mixed = cover(0.5f, none, 1), rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    Chosen c = PLAIN;
    c.depth_test = 0;
    c.stencil = 1;
    begin();
    begin_pass(&t, 0.0f, 0.0f, 0.0f, 1.0f);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, mkpipe(&d));
    choose(&c);
    bind_corners(&mixed);
    for (int i = 0; i < W / CELL * (H / CELL); i++) {
        set_vp(i % (W / CELL) * CELL, i / (W / CELL) * CELL, CELL, CELL, 0, 0, W, H);
        for (int pass = 0; pass < 3; pass++) {
            VkStencilOpState f = side((i + pass) % 8, (i / 8 + 3 * pass) % 8, (uint32_t)(i * 5 + pass)), b = side((i + 3) % 8, (i / 8 + 2 + pass) % 8, 130);
            if (pass == 0) f = b = (VkStencilOpState){ .passOp = VK_STENCIL_OP_REPLACE, .compareOp = VK_COMPARE_OP_ALWAYS, .writeMask = 255, .reference = (uint32_t)i * 7 };
            choose_side(VK_STENCIL_FACE_FRONT_BIT, f);
            choose_side(VK_STENCIL_FACE_BACK_BIT, b);
            vkCmdDraw(cb, 6, 1, 0, 0);
        }
    }
    show_stencil(show);
    finish(&t, "dynamic_stencil", &rb);
    g_sfmt = VK_FORMAT_UNDEFINED;
}

// The middle of a pixel as a corner. Lines that run along one axis cover the same pixels under every rule Vulkan allows, apart from their ends.
static void corner_at(float *v, int x, int y, const float *color)
{
    v[0] = ((float)x + 0.5f) * 2 / W - 1; v[1] = ((float)y + 0.5f) * 2 / H - 1; v[2] = 0.5f;
    memcpy(v + 3, color, 16);
}

static void case_lines(void)
{
    const float a[4] = { 1, 0.8f, 0.2f, 1 }, b[4] = { 0.1f, 0.6f, 1, 1 };
    float v[64][7];
    int n = 0;
    for (int i = 0; i < 20; i++) corner_at(v[n++], 2 + i * 3, 2 + i % 5, i % 2 ? a : b);
    for (int i = 0; i < 10; i++) { corner_at(v[n++], i % 2 ? 3 : 40, 10 + i * 2 - i % 2 * 2, i % 2 ? a : b); }
    const int turns[8][2] = { { 5, 30 }, { 60, 30 }, { 60, 45 }, { 10, 45 }, { 10, 35 }, { 50, 35 }, { 50, 40 }, { 20, 40 } };
    for (int i = 0; i < 8; i++) corner_at(v[n++], turns[i][0], turns[i][1], b);
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0);
    VkDescriptorSetLayout dsl;
    PipeDesc d = grid_desc(&t, mklayout(0, 0, &dsl));
    d.vs = "points.vert";
    d.cull = VK_CULL_MODE_FRONT_AND_BACK; // is only about triangles
    Buf vb = mkvec(v, sizeof v, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT), rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    const int first[4] = { 0, 20, 30, 38 };
    VkDeviceSize off = 0;
    begin();
    begin_pass(&t, 0.0f, 0.0f, 0.0f, 1.0f);
    set_vp(0, 0, W, H, 0, 0, W, H);
    vkCmdBindVertexBuffers(cb, 0, 1, &vb.b, &off);
    for (int k = 0; k < 3; k++) {
        d.topology = 1 + VK_PRIMITIVE_TOPOLOGY_POINT_LIST + k;
        vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, mkpipe(&d));
        vkCmdDraw(cb, first[k + 1] - first[k], 1, first[k], 0);
    }
    finish(&t, "lines", &rb);
}

static VkCommandBuffer secondary(VkFormat color)
{
    VkCommandPoolCreateInfo pi = { .sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO };
    VkCommandPool pool;
    vkCreateCommandPool(dev, &pi, 0, &pool);
    VkCommandBufferAllocateInfo ai = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, .commandPool = pool, .level = VK_COMMAND_BUFFER_LEVEL_SECONDARY, .commandBufferCount = 1 };
    VkCommandBuffer r;
    vkAllocateCommandBuffers(dev, &ai, &r);
    VkCommandBufferInheritanceRenderingInfo ri = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_INHERITANCE_RENDERING_INFO, .colorAttachmentCount = 1, .pColorAttachmentFormats = &color, .rasterizationSamples = VK_SAMPLE_COUNT_1_BIT };
    VkCommandBufferInheritanceInfo ii = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_INHERITANCE_INFO, .pNext = &ri };
    VkCommandBufferBeginInfo bi = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO, .flags = VK_COMMAND_BUFFER_USAGE_RENDER_PASS_CONTINUE_BIT, .pInheritanceInfo = &ii };
    vkBeginCommandBuffer(r, &bi);
    return r;
}

// Triangles out of a secondary command buffer; one buffer says what to draw, another how many of it. Then a part of the picture moves.
static void case_indirect(void)
{
    enum { STEP = 6 };
    const float shape[] = { -0.2f, -0.2f, 0.2f, -0.2f, 0.0f, 0.25f, 0.0f, -0.25f, 0.2f, 0.2f, -0.2f, 0.2f };
    const uint32_t plain[3][STEP] = { { 3, 2, 0, 0 }, { 3, 1, 3, 2 }, { 6, 9, 0, 0 } }, indexed[2][STEP] = { { 3, 1, 1, 0, 3 }, { 3, 2, 0, 3, 4 } }, counts[2] = { 77, 2 };
    const uint16_t order[] = { 0, 1, 2, 0 };
    float places[8][6];
    for (int i = 0; i < 8; i++) {
        const float p[6] = { -0.75f + 0.5f * (float)(i % 4), i / 4 ? 0.45f : -0.45f, 0.2f + 0.1f * (float)i, i % 2 ? 0.9f : 0.3f, i % 3 ? 0.2f : 1.0f, 1 };
        memcpy(places[i], p, sizeof p);
    }
    Target t = mktarget(VK_FORMAT_R8G8B8A8_UNORM, 0);
    Img moved = mkimg(t.fmt, W, H, VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_SAMPLED_BIT, VK_IMAGE_ASPECT_COLOR_BIT);
    VkDescriptorSetLayout dsl;
    PipeDesc d = { "inst.vert", "inst.frag", t.fmt, VK_FORMAT_UNDEFINED, 0, 0, 1, 8, { VK_FORMAT_R32G32_SFLOAT, VK_FORMAT_R32G32_SFLOAT }, { 0, 0 }, mklayout(0, 0, &dsl) };
    d.inst = 1;
    VkPipeline pipe = mkpipe(&d);
    Buf vb = mkvec(shape, sizeof shape, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT), ib = mkvec(order, sizeof order, VK_BUFFER_USAGE_INDEX_BUFFER_BIT);
    Buf inst = mkbuf(sizeof places, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    Buf a = mkvec(plain, sizeof plain, VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT), b = mkvec(indexed, sizeof indexed, VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT);
    Buf c = mkvec(counts, sizeof counts, VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT), rb = mkbuf(W * H * 4, VK_BUFFER_USAGE_TRANSFER_DST_BIT);
    VkCommandBuffer primary = cb, inner = secondary(t.fmt);
    const VkBuffer both[2] = { vb.b, inst.b };
    const VkDeviceSize offs[2] = { 0, 0 };
    cb = inner;
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS, pipe);
    set_vp(0, 0, W, H, 0, 0, W, H);
    vkCmdBindVertexBuffers(cb, 0, 2, both, offs);
    vkCmdBindIndexBuffer(cb, ib.b, 0, VK_INDEX_TYPE_UINT16);
    vkCmdDrawIndirectCount(cb, a.b, 0, c.b, 4, 3, STEP * 4);
    vkCmdDrawIndexedIndirect(cb, b.b, 0, 2, STEP * 4);
    vkEndCommandBuffer(cb);
    cb = primary;
    begin();
    vkCmdUpdateBuffer(cb, inst.b, 0, sizeof places, places);
    after_writes();
    g_contents = VK_RENDERING_CONTENTS_SECONDARY_COMMAND_BUFFERS_BIT;
    begin_pass(&t, 0.1f, 0.1f, 0.2f, 1.0f);
    g_contents = 0;
    vkCmdExecuteCommands(cb, 1, &inner);
    vkCmdEndRendering(cb);
    transition(t.color.i, VK_IMAGE_ASPECT_COLOR_BIT, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL);
    transition(moved.i, VK_IMAGE_ASPECT_COLOR_BIT, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
    for (int half = 0; half < 2; half++) {
        VkImageCopy2 r = { .sType = VK_STRUCTURE_TYPE_IMAGE_COPY_2, .srcSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 }, .srcOffset = { half * W / 2, 0, 0 }, .dstSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 },
            .dstOffset = { (1 - half) * W / 2, 0, 0 }, .extent = { W / 2, H, 1 } };
        VkCopyImageInfo2 ci = { .sType = VK_STRUCTURE_TYPE_COPY_IMAGE_INFO_2, .srcImage = t.color.i, .srcImageLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, .dstImage = moved.i,
            .dstImageLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, .regionCount = 1, .pRegions = &r };
        vkCmdCopyImage2(cb, &ci);
    }
    t.color = moved;
    readback(&t, "indirect", &rb, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
}

typedef struct { VkDescriptorBufferInfo out, last, part[3], tint[2]; } ArrayData;

static VkDescriptorSet write_arrays(VkDescriptorSetLayout dsl, const ArrayData *data)
{
    const VkDescriptorPoolSize ps[2] = { { VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 5 }, { VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, 2 } };
    VkDescriptorPoolCreateInfo pi = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, .maxSets = 1, .poolSizeCount = 2, .pPoolSizes = ps };
    VkDescriptorPool pool;
    vkCreateDescriptorPool(dev, &pi, 0, &pool);
    VkDescriptorSetAllocateInfo ai = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, .descriptorPool = pool, .descriptorSetCount = 1, .pSetLayouts = &dsl };
    VkDescriptorSet set = 0;
    vkAllocateDescriptorSets(dev, &ai, &set);
    const size_t each = sizeof(VkDescriptorBufferInfo);
    const VkDescriptorUpdateTemplateEntry e[4] = { { 0, 0, 1, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, offsetof(ArrayData, out), each }, { 2, 0, 3, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, offsetof(ArrayData, part), each },
        { 5, 0, 2, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, offsetof(ArrayData, tint), each }, { 7, 0, 1, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, offsetof(ArrayData, last), each } };
    VkDescriptorUpdateTemplateCreateInfo ti = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_UPDATE_TEMPLATE_CREATE_INFO, .descriptorUpdateEntryCount = 4, .pDescriptorUpdateEntries = e, .descriptorSetLayout = dsl };
    VkDescriptorUpdateTemplate how = 0;
    check("vkCreateDescriptorUpdateTemplate", vkCreateDescriptorUpdateTemplate(dev, &ti, 0, &how) == VK_SUCCESS && how);
    vkUpdateDescriptorSetWithTemplate(dev, set, how, data);
    return set;
}

static void case_arrays(void)
{
    uint32_t shade[3][W];
    for (int i = 0; i < 3; i++) for (int x = 0; x < W; x++) shade[i][x] = (uint32_t)(x * (i + 2) + 40 * i);
    const uint32_t tint[2][4] = { { 3, 1, 1, 1 }, { 9, 5, 60, 9 } }, add = 21;
    Buf out = mkbuf(W * H * 4, VK_BUFFER_USAGE_STORAGE_BUFFER_BIT), last = mkvec(&add, 4, VK_BUFFER_USAGE_STORAGE_BUFFER_BIT);
    ArrayData data = { .out = { out.b, 0, VK_WHOLE_SIZE }, .last = { last.b, 0, VK_WHOLE_SIZE } };
    for (int i = 0; i < 3; i++) data.part[i] = (VkDescriptorBufferInfo){ mkvec(shade[i], sizeof shade[i], VK_BUFFER_USAGE_STORAGE_BUFFER_BIT).b, 0, VK_WHOLE_SIZE };
    for (int i = 0; i < 2; i++) data.tint[i] = (VkDescriptorBufferInfo){ mkvec(tint[i], sizeof tint[i], VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT).b, 0, VK_WHOLE_SIZE };
    const VkDescriptorSetLayoutBinding b[4] = { { 7, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1, VK_SHADER_STAGE_COMPUTE_BIT, 0 }, { 2, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 3, VK_SHADER_STAGE_COMPUTE_BIT, 0 },
        { 5, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, 2, VK_SHADER_STAGE_COMPUTE_BIT, 0 }, { 0, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1, VK_SHADER_STAGE_COMPUTE_BIT, 0 } };
    Kernel k = build_kernel("arrays.comp", 0, b, 4);
    k.set = write_arrays(k.sets, &data);
    begin();
    use_kernel(&k, W, H);
    vkCmdDispatch(cb, W * H / 8, 1, 1);
    submit_kernels("arrays");
    write_picture("arrays", out.p, 0);
}

static void case_states(void)
{
    case_dynamic();
    case_dynamic_stencil();
    case_lines();
    case_indirect();
    case_arrays();
}
